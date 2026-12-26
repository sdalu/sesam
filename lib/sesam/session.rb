# frozen_string_literal: true

require "base64"
require "openssl"

require "rack"

require "sesam/signed"
require "sesam/tokens"

module Sesam
    # A browser's proof of who it is, once signed in: a cookie carrying
    # a name and an expiry signed together, and no secret at all. A
    # stolen session is a session, while the key in a cookie would
    # also be the bearer token for every program. A password and a
    # passkey both end here (an invitation sets one of them, and signs
    # no one in), so everything after reads one thing.
    #
    # Signed with a secret the application keeps, which outlives the
    # process: a secret made per boot would sign everybody out at every
    # restart. Nothing on the server holds a session to revoke: its
    # holder asks whether the name still exists, and whether it was
    # given since the user's sessions were last ended (Held#issued).
    #
    # A passkey's ceremony is two requests, and the challenge the
    # first makes must reach the second, before there is any session
    # to keep it in: it goes back to the browser signed the same way,
    # for minutes, and comes back to be checked. Signed rather than
    # stored: a challenge nobody can forge is as safe held by the
    # client, and no table has to be swept.
    class Session
        # How long a ceremony's challenge lasts, in seconds: the gap
        # between asking the authenticator and its answer.
        CEREMONY = 300

        # How a session was given: by its user's own proof (FIRST: a
        # password, a passkey), followed by a second one where the
        # application asks for it (SECOND, the pair written "F+S":
        # password+totp), or by the application on their behalf
        # (MARKED: a one-shot link, someone acting as them), which no
        # change of a way in accepts. A how not in HOWS is refused, so a
        # pair read by an older sesam is no session at all.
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

        # A session as the cookie holds it: whose, when it was given, in
        # milliseconds (a user's sessions end at once, and a session
        # given a moment before must not outlive that), how (HOWS; nil
        # for one given before sesam said), and by whom, for a marked
        # one (the application's name for who gave it).
        Held = Data.define(:name, :issued, :how, :by) do
            def initialize(name:, issued:, how: nil, by: nil) = super
            def marked? = MARKED.include?(how)

            # The proofs given, first then second: [] for none said.
            def proofs = Session.proofs_of(how)
        end

        # The proofs a session's `how` says were given ("password+totp":
        # both), none for a marked one or one given before sesam said.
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
            @tokens   = Tokens.new(secret)
            @lifetime = lifetime
            @marked_for = marked_for_of(marked_for, lifetime)
            @cookie   = cookie
            @ceremony = ceremony
            freeze
        end

        # The cookie for `name`, scoped to `mount`: the application's
        # (its prefix), not a sub-application's SCRIPT_NAME, or a page
        # mounted beside it would never receive it. Secure, so never
        # sent in clear; HttpOnly, away from scripts; SameSite=Lax, not
        # spent by another site's request. `how` and `by` as Held says
        # (ArgumentError for a `how` not in HOWS, or `by` without one);
        # without them the cookie is as it was before sesam said how,
        # byte for byte. A marked one lasts marked_for.
        def cookie_for(name, mount, how: nil, by: nil, now: Time.now)
            held = [name, Stamp.ms(now), *mark(how, by)].join(":")
            seconds = MARKED.include?(how) ? @marked_for : @lifetime
            attributes(stamp(held, now + seconds), mount, seconds)
        end

        # The name the request's session says, or nil: forged,
        # tampered with or expired alike, which the holder of a bad
        # cookie need not be told apart.
        def name_from(env, now: Time.now) = held_from(env, now:)&.name

        # The session the request holds (Held), or nil.
        # How is the third field, by the last, which may hold colons
        # (lan:192.0.2.7). An older sesam reads a third field as part of
        # the moment and refuses the cookie: a session it could not tell
        # was marked is never taken for one its user proved.
        def held_from(env, now: Time.now)
            name, issued, how, by = unstamp(cookie_in(env, @cookie), now)
                                    &.split(":", 4)
            return nil if name.nil? || (how && !HOWS.include?(how))
            Held.new(name:, issued: Integer(issued), how:, by:)
        rescue ArgumentError, TypeError
            nil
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
                     by: found.data)
        end

        # The cookie carrying a ceremony's challenge.
        def challenge_cookie(challenge, mount, now: Time.now)
            attributes(stamp(challenge, now + CEREMONY), mount, CEREMONY)
        end

        # The challenge the request's ceremony began with, or nil.
        def challenge_from(env, now: Time.now)
            unstamp(cookie_in(env, @ceremony), now)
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

        # The fields after the moment: none, how, or how and by, which a
        # marked one must say.
        def mark(how, by)
            return [] if how.nil? && by.nil?
            raise ArgumentError, "how: one of #{HOWS.join(", ")}" unless
                HOWS.include?(how)
            raise ArgumentError, "by: no spaces" if by.to_s.match?(/\s/)
            if MARKED.include?(how) && by.to_s.empty?
                raise ArgumentError, "by: who gives a #{how} session"
            end
            [how, by].compact
        end

        def attributes(value, mount, seconds)
            { value:, max_age: seconds,
              path: mount.to_s.empty? ? "/" : mount.to_s,
              secure: true, httponly: true, same_site: :lax }
        end

        def cookie_in(env, name) = Rack::Request.new(env).cookies[name].to_s

        def stamp(value, expiry) = Signed.stamp(value, expiry, @secret)

        def unstamp(offered, now) = Signed.unstamp(offered, now, @secret)
    end
end
