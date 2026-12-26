# frozen_string_literal: true

require "base64"
require "openssl"

require "rack"

require "sesam/signed"
require "sesam/tokens"

module Sesam
    # A browser's proof of who it is, once signed in: a cookie carrying
    # a name, its user's generations and an expiry signed together, and
    # no secret at all. A stolen session is a session, while the key in
    # a cookie would also be the bearer token for every program. A
    # password and a passkey both end here (an invitation sets one of
    # them, and signs no one in), so everything after reads one thing.
    #
    # Signed with a key derived from a secret the application keeps,
    # which outlives the process: a secret made per boot would sign
    # everybody out at every restart; derived for session cookies, so
    # that no token (Tokens, under keys of their own) passes for one.
    # Nothing on the server holds a session to revoke: its holder asks
    # whether the name still exists, and whether the generations the
    # session was given under are still the user's (Users#gens).
    #
    # A passkey's ceremony is two requests, and the challenge the
    # first makes must reach the second, before there is any session
    # to keep it in: it goes back to the browser signed, for minutes,
    # and comes back to be checked. Signed rather than stored: a
    # challenge nobody can forge is as safe held by the client.
    class Session
        # How long a ceremony's challenge lasts, in seconds: the gap
        # between asking the authenticator and its answer.
        CEREMONY = 300

        # How a session was given: by its user's own proof (FIRST: a
        # password, a passkey), followed by a second one where the
        # application asks for it (SECOND, the pair written "F+S":
        # password+totp), or by the application on their behalf
        # (MARKED: a one-shot link, someone acting as them), which no
        # change of a way in accepts. A how not in HOWS is refused, when
        # a cookie is made and when it is read.
        FIRST = %w[password passkey].freeze
        SECOND = %w[passkey totp code].freeze
        MARKED = %w[link as].freeze
        HOWS = (FIRST + FIRST.product(SECOND).filter_map do |first, second|
            "#{first}+#{second}" unless first == second
        end + MARKED).freeze

        # How long a marked session lasts at most unless told, in
        # seconds.
        MARKED_FOR = 3600

        # How long a one-shot link lasts, in seconds: to be opened at
        # once, not kept.
        LINK_FOR = 900

        # A generation as a cookie carries it (Store.random_id's).
        GEN = /\A[\w-]+\z/

        # What a session cookie's key is derived with, from the secret.
        COOKIE_KEY = "sesam cookie session"

        # A session as the cookie holds it: whose, when it was given, in
        # milliseconds (what fresh_for reads), how (HOWS), by whom, for
        # a marked one (the application's name for who gave it), and the
        # user's sessions and given generations it was given under
        # (Users#gens; nil for a link's, which gives a session and is
        # none).
        Held = Data.define(:name, :issued, :how, :by, :sessions, :given) do
            def marked? = MARKED.include?(how)

            # The proofs given, first then second: [] for a marked one.
            def proofs = Session.proofs_of(how)
        end

        # The proofs a session's `how` says were given ("password+totp":
        # both), none for a marked one or for none said.
        def self.proofs_of(how)
            return [] if how.nil? || MARKED.include?(how)
            how.split("+")
        end

        # The names of the cookie holding a session and of the one
        # holding a ceremony's challenge; the tokens signed with the same
        # secret (Tokens).
        attr_reader :cookie, :ceremony, :tokens

        # secret: a String of 32 bytes or more (ArgumentError else);
        # lifetime: in seconds; marked_for: a marked session's, MARKED_FOR
        # or lifetime unless given, the shorter (ArgumentError for one
        # given longer than lifetime: a marked session outliving any
        # other is a mistake, not a wish to shorten). cookie, ceremony:
        # the cookies' names, the application's own (a name changed signs
        # everyone out).
        def initialize(secret, lifetime:, marked_for: nil,
                       cookie: "sesam_session", ceremony: "sesam_ceremony")
            @secret   = Signed.secret(secret)
            @key      = OpenSSL::HMAC.digest("SHA256", @secret, COOKIE_KEY)
            @tokens   = Tokens.new(secret)
            @lifetime = lifetime
            @marked_for = marked_for_of(marked_for, lifetime)
            @cookie   = cookie
            @ceremony = ceremony
            freeze
        end

        # The cookie for `name`, given under `gens` (Users#gens: its
        # sessions and given generations), scoped to `mount`: the
        # application's (its prefix), not a sub-application's
        # SCRIPT_NAME, or a page mounted beside it would never receive
        # it. Secure, so never sent in clear; HttpOnly, away from
        # scripts; SameSite=Lax, not spent by another site's request.
        # `marked` is `how:` and `by:`, as Held says (ArgumentError for
        # a `how` not in HOWS, `by` holding a space, a marked one without
        # `by`, or no generations). A marked one lasts marked_for.
        def cookie_for(name, mount, gens:, now: Time.now, **marked)
            how, by = marked.values_at(:how, :by)
            held = [name, Stamp.ms(now), *generations(gens), *mark(how, by)]
            seconds = MARKED.include?(how) ? @marked_for : @lifetime
            attributes(stamp(held.join(":"), now + seconds), mount, seconds)
        end

        # The name the request's session says, or nil: forged,
        # tampered with or expired alike, which the holder of a bad
        # cookie need not be told apart.
        def name_from(env, now: Time.now) = held_from(env, now:)&.name

        # The session the request holds (Held), or nil. Its fields are
        # NAME:ISSUED_MS:SESSIONS:GIVEN:HOW:BY, by the last, which may
        # hold colons (lan:192.0.2.7), empty for none.
        def held_from(env, now: Time.now)
            fields = unstamp(cookie_in(env, @cookie), now)&.split(":", 6)
            held_of(fields) if fields&.size == 6
        end

        # A one-shot link's token for `name`, given by `by`, lasting
        # LINK_FOR (Tokens, for the purpose "link"). Spending it once is
        # the caller's to see to (Spent), and so is checking that `name`
        # exists.
        def link_for(name, by:, now: Time.now)
            mark("link", by)
            @tokens.issue("link", name, data: by, seconds: LINK_FOR, now:)
        end

        # The session a link's token gives (Held, how "link"), or nil:
        # forged, lapsed or not a link alike.
        def link_from(token, now: Time.now)
            found = @tokens.redeem("link", token, now:) or return nil
            Held.new(name: found.name, issued: found.issued, how: "link",
                     by: found.data, sessions: nil, given: nil)
        end

        # The cookie carrying a ceremony's challenge.
        def challenge_cookie(challenge, mount, now: Time.now)
            attributes(Signed.stamp(challenge, now + CEREMONY, @secret),
                       mount, CEREMONY)
        end

        # The challenge the request's ceremony began with, or nil.
        def challenge_from(env, now: Time.now)
            Signed.unstamp(cookie_in(env, @ceremony), now, @secret)
        end

        # What replaces a cookie to drop it: every attribute as it was
        # set, the path above all, or the browser keeps the old one
        # and stores this beside it.
        def forget(mount) = attributes("", mount, 0)

        private

        def marked_for_of(given, lifetime)
            return [MARKED_FOR, lifetime].min if given.nil?
            return given if given <= lifetime
            raise ArgumentError, "marked_for: at most lifetime (#{lifetime})"
        end

        # The session the fields read say, nil for a how unknown, no
        # generations or a moment that is no number.
        def held_of(fields)
            name, issued, sessions, given, how, by = fields
            return nil unless HOWS.include?(how) && !sessions.empty? &&
                              !given.empty?
            Held.new(name:, issued: Integer(issued), how:,
                     by: by.empty? ? nil : by, sessions:, given:)
        rescue ArgumentError
            nil
        end

        # The sessions and given generations of `gens`, each a word.
        def generations(gens)
            kept = [gens&.sessions, gens&.given]
            return kept if kept.all? { it.is_a?(String) && GEN.match?(it) }
            raise ArgumentError, "gens: the user's generations (Users#gens)"
        end

        # How and by whom, which a marked one must say; empty for none.
        def mark(how, by)
            raise ArgumentError, "how: one of #{HOWS.join(", ")}" unless
                HOWS.include?(how)
            raise ArgumentError, "by: no spaces" if by.to_s.match?(/\s/)
            if MARKED.include?(how) && by.to_s.empty?
                raise ArgumentError, "by: who gives a #{how} session"
            end
            [how, by.to_s]
        end

        def attributes(value, mount, seconds)
            { value:, max_age: seconds,
              path: mount.to_s.empty? ? "/" : mount.to_s,
              secure: true, httponly: true, same_site: :lax }
        end

        def cookie_in(env, name) = Rack::Request.new(env).cookies[name].to_s

        def stamp(value, expiry) = Signed.stamp(value, expiry, @key)

        def unstamp(offered, now) = Signed.unstamp(offered, now, @key)
    end
end
