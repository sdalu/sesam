# frozen_string_literal: true

require "base64"
require "openssl"

require "rack"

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

        # How a session was given: by its user's own proof (a password,
        # a passkey), or by the application on their behalf (MARKED: a
        # one-shot link, someone acting as them), which no change of a
        # way in accepts.
        HOWS = %w[password passkey link as].freeze
        MARKED = %w[link as].freeze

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
        end

        # The names of the cookie holding a session and of the one
        # holding a ceremony's challenge.
        attr_reader :cookie, :ceremony

        # lifetime: in seconds; marked_for: a marked session's, at most
        # lifetime. cookie, ceremony: the cookies' names, the
        # application's own (a name changed signs everyone out).
        def initialize(secret, lifetime:, marked_for: MARKED_FOR,
                       cookie: "sesam_session", ceremony: "sesam_ceremony")
            @secret   = secret
            @links    = OpenSSL::HMAC.digest("SHA256", secret, "sesam link")
            @lifetime = lifetime
            @marked_for = [marked_for, lifetime].min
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
        # LINK_FOR: signed under a key of its own, derived from the
        # secret, so that no token passes for a session and no session
        # for a token. Spending it once is the caller's to see to
        # (Spent), and so is checking that `name` exists.
        def link_for(name, by:, now: Time.now)
            mark("link", by)
            stamp("#{name}:#{Stamp.ms(now)}:#{by}", now + LINK_FOR, @links)
        end

        # The session a link's token gives (Held, how "link"), or nil:
        # forged, lapsed or not a link alike.
        def link_from(token, now: Time.now)
            name, issued, by = unstamp(token.to_s, now, @links)
                               &.split(":", 3)
            return nil unless name && by
            Held.new(name:, issued: Integer(issued), how: "link", by:)
        rescue ArgumentError, TypeError
            nil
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

        def stamp(value, expiry, key = @secret)
            payload = Base64.urlsafe_encode64("#{value} #{expiry.to_i}",
                                              padding: false)
            "#{payload}.#{sign(payload, key)}"
        end

        def unstamp(offered, now, key = @secret)
            payload, mac = offered.split(".", 2)
            return nil unless payload && mac && signed?(payload, mac, key)
            value, expiry = decode(payload)
            value if value && expiry > now.to_i
        end

        def sign(payload, key)
            Base64.urlsafe_encode64(
                OpenSSL::HMAC.digest("SHA256", key, payload), padding: false
            )
        end

        def signed?(payload, mac, key)
            OpenSSL.secure_compare(sign(payload, key), mac)
        end

        def decode(payload)
            value, expiry = Base64.urlsafe_decode64(payload).split(" ", 2)
            [value, expiry.to_i]
        rescue ArgumentError
            [nil, 0]
        end
    end
end
