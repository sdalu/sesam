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
            MOUNT = %r{\A(?:/[A-Za-z0-9\-._~!$&'()*+=:@%]*)+\z}

            private

            # The Session, or none.
            def session_of(given)
                return given if given.nil? || given.is_a?(Sesam::Session)
                raise Error, "session: a Sesam::Session, not a #{given.class}"
            end

            # The Throttle, a quarter of an hour's unless given; one
            # given answers what sesam asks of it (THROTTLE).
            def throttle_of(given)
                return Throttle.new(window: 900) if given.nil?
                return given if THROTTLE.all? { given.respond_to?(it) }
                raise Error, "throttle: answering #{THROTTLE.join(", ")}"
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

            # What is accepted (Accept): as given, or unless given every way in
            # where there is a session and keys alone where there is none. A
            # browser's way in (a password, a passkey) said where there is no
            # session is refused: it would sign in to nothing.
            def accept_of(given, session)
                return Accept.new(session ? Accept::ALL : %w[key]) if given.nil?
                accept = given.is_a?(Accept) ? given : Accept.new(given)
                return accept if session || accept.sign_in.empty?
                raise Error, "accept: #{accept.sign_in.join(", ")} wants a " \
                             "session, and there is none"
            end

            # The proofs offered (Proofs), each ending in a session.
            def proofs_of(given, session)
                proofs = Proofs.new(given)
                return proofs if proofs.empty? || session
                raise Error, "proofs: a proof ends in a session, and " \
                             "there is no session"
            rescue ArgumentError => e
                raise Error, e.message
            end

            # The Passkey, kept where passkeys sign in (`accept`) or prove
            # (`proofs`), and refused where neither would use it (a setting
            # that does nothing) or there is no session for it to end in.
            def passkey_of(passkey, accept, proofs, session)
                return nil unless passkey
                unless accept.include?("passkey") || proofs.offers?("passkey")
                    raise Error, "passkey: given, and neither accept " \
                                 "nor proofs names passkey"
                end
                session or raise Error, "passkey: passkeys end in a " \
                                        "session, and there is no session"
                passkey!(passkey)
            end

            # `given`, a Sesam::Passkey: none is, where sesam/passkey
            # (and webauthn with it) was never loaded.
            def passkey!(given)
                return given if defined?(Sesam::Passkey) &&
                                given.is_a?(Sesam::Passkey)
                raise Error, "passkey: a Sesam::Passkey, not a #{given.class}"
            end

            # set[key], one of `allowed` (compared as text where they are).
            def one_of!(set, key, allowed)
                given = set[key]
                given = given.to_s if allowed.all?(String)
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

            # The cookie path: none (the whole site), or a path from "/"
            # (MOUNT); any other would be a cookie no browser sends
            # back, or one whose Set-Cookie it ends.
            def mount_of(given)
                mount = given.to_s
                return mount if mount.empty? || MOUNT.match?(mount)
                raise Error,
                      "mount: empty or a path from /, not #{mount.inspect}"
            end

            # The application's name, which names a header, a realm and an
            # env key: ASCII letters, digits and -, from a letter. An
            # underscore would make a header some proxies drop.
            def app_of(given)
                name = given.to_s
                return name if APP.match?(name)
                raise Error, "app: ASCII letters, digits and -, from a " \
                             "letter, not #{name.inspect}"
            end

            # A store, as a callable yielding it, the same each time. A
            # database given bare is refused here, not at the first request
            # (it answers `call`, though not as a store's callable).
            def store_of(store)
                if STORE.all? { store.respond_to?(it) }
                    return ->(&block) { block.call(store) }
                end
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
