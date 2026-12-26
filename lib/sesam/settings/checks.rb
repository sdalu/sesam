# frozen_string_literal: true

module Sesam
    class Settings
        # A setting no gate could work with.
        class Error < Sesam::Error; end

        # How each setting's value is checked, apart from what Settings
        # holds: a value no gate could work with is refused when the
        # Settings is made (Error), never at a request.
        module Checks
            private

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
                return passkey if session
                raise Error, "passkey: passkeys end in a session, and " \
                             "there is no session"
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

            # The cookie path: none (the whole site), or a path from "/";
            # any other would be a cookie no browser sends back.
            def mount_of(given)
                mount = given.to_s
                return mount if mount.empty? || mount.start_with?("/")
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
