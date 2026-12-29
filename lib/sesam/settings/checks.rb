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

            # The throttle, where codes are mailed (a list names
            # "code"), counting a code's guesses (Throttle#window) for as
            # long as the code lives at the least: a count lapsing first
            # would let the guesses start again.
            def code_window!(throttle, confirms)
                return unless confirms.include?("code")
                lives = %w[code.second code.confirm]
                        .map { Tokens.purpose(it).longest }.max
                window = throttle.window if throttle.respond_to?(:window)
                return if window.is_a?(Numeric) && window >= lives
                raise Error, "throttle: a window of #{lives} seconds at " \
                             "the least, the life of a mailed code"
            end

            # set[key], seconds as a whole number more than 0: none, or
            # a fraction rounded away, would last no time.
            def seconds!(set, key)
                given = set[key]
                return given if given.is_a?(Integer) && given.positive?
                raise Error, "#{key}: seconds, a whole number more than 0"
            end

            # Whether `value` is the seconds a link may last: a whole
            # number from 1 to what a token lasts at the longest, since
            # an open link blocks every new ask for its life.
            def lasts?(value)
                value.is_a?(Integer) && value.between?(1, Tokens::LONGEST)
            end

            def lasts_said(value)
                "seconds, a whole number from 1 to #{Tokens::LONGEST}, " \
                    "not #{value.inspect}"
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
            # a path from "/" (CookiePath), "/" for the whole site; any
            # other would be a cookie no browser sends back, or one
            # whose Set-Cookie it ends; and one the session's cookies
            # may be given under (Session::Cookies.unkept), or a
            # sign-in would answer 200 and sign no one in. A frozen copy,
            # as every String taken here.
            def cookie_path_of(given, session)
                path = -given.to_s
                unless CookiePath.taken?(path)
                    raise Error,
                          "cookie_path: a path from /, not #{path.inspect}"
                end
                names = [session&.cookie, session&.ceremony]
                said = Session::Cookies.unkept(names, path)
                raise Error, said if said
                path
            end

            # Error where `proxies` is not given and a session or a LAN
            # is, [] saying none: a proxy left out is every client it
            # forwards, a stranger's wrong passwords counted against them
            # all, and on the LAN each one a LAN caller. A Bearer key is
            # counted by no address, so keys alone want none said.
            def proxies_said!(set, lan)
                return if set[:session].nil? && lan.to_a.empty?
                raise Error, "proxies: wanted with a session or a lan: the " \
                             "proxies clients come through, [] where they " \
                             "connect directly; one left out counts every " \
                             "client behind it as itself"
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
                raise Error, "store: #{Sesam.lacking(store)}" if halfway?(store)
                raise Error, "store: a store, or a callable yielding one; " \
                             "a Sequel database is given as " \
                             "SequelStore.new(db), from sesam/sequel"
            end

            # Whether `store` is written as a store but lacks some of its
            # calls (one for an older sesam), not a Sequel database given
            # bare: it is told what it lacks.
            def halfway?(store)
                return false unless store.respond_to?(:transaction)
                !(defined?(::Sequel::Database) &&
                  store.is_a?(::Sequel::Database))
            end
        end
    end
end
