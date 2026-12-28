# frozen_string_literal: true

module Sesam
    class Settings
        # A setting no gate could work with.
        class Error < Sesam::Error; end

        # How each setting's value is checked, apart from what Settings
        # holds: a value no gate could work with is refused when the
        # Settings is made (Error), never at a request.
        module Checks
            # What sesam asks of a throttle (Throttle).
            THROTTLE = %i[attempt! release! retry_in clear!
                          clear_prefix!].freeze

            # A cookie's path: segments from "/", each of a URI path's
            # characters (RFC 3986) but ";" and ",", which Rack writes
            # into Set-Cookie as given, and where they would end the
            # Path or the cookie.
            COOKIE_PATH = %r{\A(?:/[A-Za-z0-9\-._~!$&'()*+=:@%]*)+\z}

            private

            # The Session, or none.
            def session_of(given)
                return given if given.nil? || given.is_a?(Sesam::Session)
                raise Error, "session: a Sesam::Session, not a #{given.class}"
            end

            # The counter set[key] (`throttle`, `recovery_daily`), a
            # Throttle over `window` seconds unless given; one given
            # answers what sesam asks of a throttle (THROTTLE).
            def counter_of(set, key, window)
                given = set[key]
                return Throttle.new(window:) if given.nil?
                return given if THROTTLE.all? { given.respond_to?(it) }
                raise Error, "#{key}: answering #{THROTTLE.join(", ")}"
            end

            # The throttle, where codes are mailed (proofs "code"),
            # counting a code's guesses (Throttle#window) for as long as
            # the code lives at the least: a count lapsing first would
            # let the guesses start again.
            def code_window!(throttle, proofs)
                return unless proofs.offers?("code")
                lives = %w[code.second code.confirm]
                        .map { Tokens.purpose(it).longest }.max
                window = throttle.window if throttle.respond_to?(:window)
                return if window.is_a?(Numeric) && window >= lives
                raise Error, "throttle: a window of #{lives} seconds at " \
                             "the least, the life of a mailed code"
            end

            # The app's Totp where proofs offers totp; one given where
            # it does not is a setting that does nothing.
            def totp_of(given, proofs)
                return given if proofs.offers?("totp")
                return nil if given.nil?
                raise Error, "totp: given, and proofs names no totp"
            end

            # Whether a link may be asked for (true or false): a link
            # ends in a session, refused where there is none.
            def recovery_of(given, session)
                recovery = one_of!({ recovery: given }, :recovery,
                                   [true, false])
                return recovery if session || !recovery
                raise Error, "recovery: a link ends in a session, and " \
                             "there is no session"
            end

            # set[key], seconds as a whole number more than 0: none, or
            # a fraction rounded away, would last no time.
            def seconds!(set, key)
                given = set[key]
                return given if given.is_a?(Integer) && given.positive?
                raise Error, "#{key}: seconds, a whole number more than 0"
            end

            # set[key], one of `allowed` (compared as text where they
            # are, then a frozen copy: the caller's String changed after
            # changes nothing here).
            def one_of!(set, key, allowed)
                given = set[key]
                given = -given.to_s if allowed.all?(String)
                return given if allowed.include?(given)
                raise Error, "#{key}: one of #{allowed.join(", ")}"
            end

            # The names no user may take: a list of names, which a single
            # name or symbols would silently reserve nothing of.
            def reserved_of(given)
                if given.is_a?(Array) && given.all?(String)
                    return given.map { it.dup.freeze }.freeze
                end
                raise Error,
                      "reserved: an Array of Strings, not #{given.inspect}"
            end

            # The cookies' path, which scopes them and routes nothing:
            # a path from "/" (COOKIE_PATH), "/" for the whole site; any
            # other would be a cookie no browser sends back, or one
            # whose Set-Cookie it ends. A frozen copy, as every String
            # taken here.
            def cookie_path_of(given)
                path = -given.to_s
                return path if COOKIE_PATH.match?(path)
                raise Error,
                      "cookie_path: a path from /, not #{path.inspect}"
            end

            # The application's name, which names a header, a realm and an
            # env key: ASCII letters, digits and -, from a letter. An
            # underscore would make a header some proxies drop. A frozen
            # copy.
            def app_of(given)
                name = -given.to_s
                return name if APP.match?(name)
                raise Error, "app: ASCII letters, digits and -, from a " \
                             "letter, not #{name.inspect}"
            end

            # A store, as a callable yielding it, the same each time. A
            # database given bare is refused here, not at the first request
            # (it answers `call`, though not as a store's callable).
            def store_of(store)
                return ->(&block) { block.call(store) } if Sesam.store?(store)
                if store.respond_to?(:call) && !store.respond_to?(:transaction)
                    return store
                end
                raise Error, "store: a store, or a callable yielding one; " \
                             "a Sequel database is given as " \
                             "SequelStore.new(db), from sesam/sequel"
            end
        end
    end
end
