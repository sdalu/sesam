# frozen_string_literal: true

require "base64"
require "openssl"

require "rack"

require "sesam/cookie_path"
require "sesam/opaque"
require "sesam/proofs"
require "sesam/signed"
require "sesam/spent"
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
    # that no token (Tokens, under keys of their own) passes for one,
    # and for the path the cookie is given for, so that a cookie of
    # another path, which a sign-out here cannot reach, is none
    # (#keys_for).
    # Nothing on the server holds a session to revoke: its holder asks
    # whether the name still exists, and whether the generations the
    # session was given under are still the user's (Users#gens).
    #
    # A passkey's ceremony is two requests, and the challenge the
    # first makes must reach the second, before there is any session
    # to keep it in: it rides in a cookie of its own (#ceremony_for),
    # holding a token of the ceremony's (Tokens, ceremony.KIND). Each
    # kind has a cookie (#ceremony_name), so that a challenge asked in
    # one tab closes no ceremony of another kind open in the next.
    class Session
        include Opaque

        # The cookies (a session's, each ceremony's) as they go to the
        # browser, each under its name and scoped to its path, and as a
        # session's comes back.
        module Cookies
            # A cookie's name as RFC 6265 has it (a token: no space, no
            # control, none of ()<>@,;:\"/[]?={}), the only one Rack sets.
            COOKIE_NAME = /\A[!#$%&'*+\-.^_`|~0-9A-Za-z]+\z/

            # How many cookies of the session's name a request may hold
            # (#cookies_in): a browser sends one for each path it was given
            # one under, and each read costs a signature's check.
            COOKIES_READ = 16

            # A name a browser keeps for the host that set it alone
            # (RFC 6265bis's prefix, read whatever its case): Secure, of
            # the path / and of no Domain, or dropped. No sibling host
            # can then set a cookie under it.
            HOST_ONLY = /\A__Host-/i

            # What is wrong with giving the cookies `names` under
            # `cookie_path`, nil for nothing: a HOST_ONLY name under any
            # path but / is a cookie the browser drops, and no one would
            # ever be signed in.
            def self.unkept(names, cookie_path)
                held = names.grep(HOST_ONLY)
                return if held.empty? || cookie_path == "/"
                "cookie_path: / for a cookie named #{held.join(" or ")}, " \
                    "which a browser drops under #{cookie_path}: name both " \
                    "cookies (Session.new's cookie: and ceremony:) " \
                    "without __Host-, and a sibling host can then set one"
            end

            # The cookies of `ceremony`'s kinds: the name, then the kind.
            def self.of_kinds(ceremony)
                Tokens::CEREMONIES.map { "#{ceremony}_#{it}" }
            end

            private

            # `cookie` and `ceremony`, each a frozen copy, unless one is no
            # cookie name, or `cookie` is `ceremony` or the cookie of one of
            # its kinds (ArgumentError).
            def cookie_names(cookie, ceremony)
                { cookie:, ceremony: }.each do |key, name|
                    next if COOKIE_NAME.match?(name)
                    raise ArgumentError, "#{key}: a cookie name (an RFC 6265 " \
                                         "token), not #{name.inspect}"
                end
                if [ceremony, *Cookies.of_kinds(ceremony)].include?(cookie)
                    raise ArgumentError, "cookie and ceremony: two names, " \
                                         "not #{cookie.inspect} for both"
                end
                [-cookie, -ceremony]
            end

            # The keys of the cookies given for `cookie_path`, the current
            # secret's first, each the secret's own (COOKIE_KEY) keying an
            # HMAC of the path: a key and a text apart, so that no two of a
            # secret and a path give one key. Each spelling of a path is a
            # path (/app and /app/ too), as it is to a browser, which keeps
            # a cookie for each.
            def keys_for(cookie_path)
                path!(cookie_path)
                @keys.map { OpenSSL::HMAC.digest("SHA256", it, cookie_path) }
            end

            # The cookie's attributes, its path checked (#path!).
            def attributes(value, cookie_path, seconds)
                path!(cookie_path)
                { value:, max_age: seconds, path: cookie_path,
                  secure: true, httponly: true, same_site: :lax }
            end

            # `cookie_path` refused unless one CookiePath.taken?
            # (ArgumentError): an empty one made the root, which would scope
            # a cookie wider than the application asked, and one no browser
            # asks for a cookie never sent back; or one the cookies' names
            # do not go under (Cookies.unkept).
            def path!(cookie_path)
                unless CookiePath.taken?(cookie_path)
                    raise ArgumentError, "cookie_path: a path from /, not " \
                                         "#{cookie_path.inspect}"
                end
                said = Cookies.unkept([@cookie, @ceremony], cookie_path)
                raise ArgumentError, said if said
            end

            # The value of each cookie `name` the request holds, in the order
            # sent, COOKIES_READ of them at most, unescaped as Rack does,
            # which keeps the first alone.
            def cookies_in(env, name)
                env["HTTP_COOKIE"].to_s.b.split(/; */n)
                                  .filter_map { it.delete_prefix!("#{name}=") }
                                  .first(COOKIES_READ).map { unescaped(it) }
            end

            def unescaped(value)
                Rack::Utils.unescape(value)
            rescue ArgumentError
                value
            end
        end
        include Cookies

        # How a session was given: by its user's own proof (Proofs.hows: a
        # first one, followed by a second where the application asks for
        # it, the pair written "F+S": password+totp), or by the
        # application on their behalf (MARKED: a one-shot link, someone
        # acting as them), which no change of a way in accepts. A how
        # neither says is refused, when a cookie is made and when it is
        # read (Session.how?).
        MARKED = %w[link as].freeze

        # Whether a session may say it was given `how`.
        def self.how?(how) = MARKED.include?(how) || Proofs.hows.include?(how)

        # How long a marked session lasts at most unless told, in
        # seconds.
        MARKED_FOR = 3600

        # A generation as a cookie carries it (Store.random_id's).
        GEN = /\A[\w-]+\z/

        # What a session cookie's key is derived with, from the secret,
        # then again with the cookie's path (#keys_for).
        COOKIE_KEY = "sesam cookie session"

        # A session as the cookie holds it: whose, when it was given, in
        # milliseconds (what fresh_for reads), how (Session.how?), by whom, for
        # a marked one (the application's name for who gave it), the
        # user's sessions and given generations it was given under
        # (Users#gens), and for one acting as them ("as") given by a
        # user, that one's sessions generation (`giver`), nil else: it
        # ends with theirs (Credential).
        Held = Data.define(:name, :issued, :how, :by, :sessions, :given,
                           :giver) do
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

        # The name of the cookie holding a session, and the one those
        # holding a ceremony's challenge begin with (#ceremony_name);
        # the tokens signed with the same secret (Tokens).
        attr_reader :cookie, :ceremony, :tokens

        # How long a session lasts, in seconds.
        attr_reader :lifetime

        # secret: a String of 32 bytes or more, or [current, *previous]
        # of them (Signed.secrets; ArgumentError else): cookies are
        # signed under the current one and read under any;
        # lifetime: in seconds, a whole number more than 0 (none, or a
        # fraction, would last no session); marked_for: a marked
        # session's, the same, MARKED_FOR unless given, never more than
        # lifetime (ArgumentError for one longer, given or not: a
        # marked session outliving any other is a mistake, and one
        # worked out from the lifetime would be a choice nobody made).
        # cookie, ceremony:
        # the cookies' names, a ceremony's followed by its kind
        # (#ceremony_name), __Host- ones unless given, which want the
        # path / (Cookies.unkept); the application's own (a name changed
        # signs everyone out), each a frozen copy: the caller's String changed
        # after changes nothing here; each a cookie name (COOKIE_NAME),
        # the session's apart from every ceremony's (ArgumentError else:
        # a name Rack refuses would raise at the first sign-in, and one
        # for both would have a ceremony overwrite the session).
        def initialize(secret, lifetime:, marked_for: nil,
                       cookie: "__Host-sesam_session",
                       ceremony: "__Host-sesam_ceremony")
            @keys = Signed.secrets(secret)
                          .map { OpenSSL::HMAC.digest("SHA256", it, COOKIE_KEY) }
            @tokens   = Tokens.new(secret)
            @lifetime = seconds!(lifetime, :lifetime)
            @marked_for = marked_for_of(marked_for, lifetime)
            @cookie, @ceremony = cookie_names(cookie.to_s, ceremony.to_s)
            freeze
        end

        # The cookie for `name`, given under `gens` (Users#gens: its
        # sessions and given generations), scoped to `cookie_path`:
        # the application's (its prefix), not a sub-application's
        # SCRIPT_NAME, or a page mounted beside it would never receive
        # it. Secure, so never sent in clear; HttpOnly, away from
        # scripts; SameSite=Lax, not spent by another site's request.
        # `marked` is `how:` and `by:`, as Held says (ArgumentError for
        # a `how` Session.how? refuses, `by` holding a space, a marked
        # one without `by`, or no generations), and `giver:`, where a
        # user acts as another (`how: "as"`), that user's generations
        # (Users#gens): without them it admits no one. A marked one lasts
        # marked_for.
        def cookie_for(name, cookie_path, gens:, now: Time.now, **marked)
            how = marked[:how]
            held = [name, Stamp.ms(now), *generations(gens), *mark(**marked)]
            seconds = MARKED.include?(how) ? @marked_for : @lifetime
            value = stamp(held.join(":"), now + seconds, cookie_path)
            attributes(value, cookie_path, seconds)
        end

        # The name the request's session says, or nil: forged,
        # tampered with, expired or of another path alike, which the
        # holder of a bad cookie need not be told apart.
        def name_from(env, cookie_path, now: Time.now)
            held_from(env, cookie_path, now:)&.name
        end

        # The session the request holds (Held) under `cookie_path`, the
        # path its cookie was given for (#cookie_for), or nil: the first
        # of its cookies (#cookies_in) that opens and is timely, a
        # browser holding one of another path beside it. Its fields are
        # NAME:ISSUED_MS:SESSIONS:GIVEN:HOW:BY, by the last, which may
        # hold colons (lan:192.0.2.7), empty for none; HOW is "as.GIVER"
        # for one a user acts by. One issued more
        # than Spent::SKEW ahead of `now` is none: a clock set back
        # would keep it fresh for as long. So is one whose expiry lies
        # past its issue plus the lifetime now (marked_for, for a
        # marked one): lowering either ends those given before, however
        # young.
        def held_from(env, cookie_path, now: Time.now)
            keys = keys_for(cookie_path)
            cookies_in(env, @cookie).each do |offered|
                held = held_in(offered, keys, now)
                return held if held
            end
            nil
        end

        # The cookie carrying a ceremony's `token` (Tokens, ceremony.KIND),
        # lasting `seconds`, as long as the token.
        def ceremony_for(token, cookie_path, seconds)
            attributes(token, cookie_path, seconds)
        end

        # The cookie of the ceremonies of `kind` (Tokens::CEREMONIES;
        # ArgumentError for none of them).
        def ceremony_name(kind)
            return "#{@ceremony}_#{kind}" if Tokens::CEREMONIES.include?(kind)
            raise ArgumentError, "kind: #{kind.inspect} is no ceremony's"
        end

        # The token of a ceremony of `kind` the request carries, the first
        # of its cookies, "" for none.
        def ceremony_in(env, kind)
            cookies_in(env, ceremony_name(kind)).first.to_s
        end

        # What replaces a cookie to drop it: every attribute as it was
        # set, the path above all, or the browser keeps the old one
        # and stores this beside it.
        def forget(cookie_path) = attributes("", cookie_path, 0)

        private

        # The session (Held) the cookie `offered` holds under `keys`,
        # nil for none.
        def held_in(offered, keys, now)
            value, expires = Signed.opened(offered, now, keys)
            fields = value&.split(":", 6)
            held = held_of(fields) if fields&.size == 6
            held if held && timely?(held, expires, now)
        end

        # Whether `held`, expiring at `expires`, was issued by `now`
        # (give or take Spent::SKEW) and lasts no longer than its kind
        # lasts now.
        def timely?(held, expires, now)
            seconds = held.marked? ? @marked_for : @lifetime
            held.issued <= Stamp.ms(now + Spent::SKEW) &&
                Stamp.ms(expires) <= held.issued + Stamp.ms(seconds)
        end

        def marked_for_of(given, lifetime)
            marked_for = given.nil? ? MARKED_FOR : seconds!(given, :marked_for)
            return marked_for if marked_for <= lifetime
            raise ArgumentError, "marked_for: #{marked_for}, at most " \
                                 "lifetime (#{lifetime}): give one"
        end

        # `given`, seconds as a whole number more than 0 (ArgumentError
        # naming `key` else).
        def seconds!(given, key)
            return given if given.is_a?(Integer) && given.positive?
            raise ArgumentError, "#{key}: seconds, a whole number more than 0"
        end

        # The session the fields read say, nil for a how unknown, no
        # generations or a moment that is no number.
        def held_of(fields)
            name, issued, sessions, given, said, by = fields
            how, giver = said.split(".", 2)
            return nil unless Session.how?(how) && !sessions.empty? &&
                              !given.empty?
            Held.new(name:, issued: Integer(issued), how:, giver:,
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

        # How, with the giver's generation for one acting ("as"), and by
        # whom, which a marked one must say; empty for none.
        def mark(how: nil, by: nil, giver: nil)
            unless Session.how?(how)
                raise ArgumentError,
                      "how: one of #{(Proofs.hows + MARKED).join(", ")}"
            end
            raise ArgumentError, "by: no spaces" if by.to_s.match?(/\s/)
            if MARKED.include?(how) && by.to_s.empty?
                raise ArgumentError, "by: who gives a #{how} session"
            end
            how = "#{how}.#{generations(giver).first}" if giver && how == "as"
            [how, by.to_s]
        end

        def stamp(value, expiry, cookie_path)
            Signed.stamp(value, expiry, keys_for(cookie_path).first)
        end
    end
end
