# frozen_string_literal: true

module Sesam
    module Web
        # Signing in with a passkey alone, open to all: the challenge,
        # then the assertion, each counted by client (Limits), since
        # anyone may ask either and each costs the store a token or a
        # spend. Part of PasskeyRoutes, whose passkeys and Passkey it
        # reads.
        module PasskeySignIn
            # A passkey alone signs in only where its authenticator
            # verifies its user (a PIN, a finger): a device merely
            # touched proves who holds it, not who they are.
            def sign_in_options
                passkey = passkey_sign_in!
                limits.challenge_counted!
                options = passkey.authentication
                ceremony.remember(options.challenge, "sign_in")
                answer(options.as_json)
            end

            # The assertion: a user back means the signature verified,
            # for a credential registered here, over the challenge set,
            # its user verified. Which of those failed is not said: it
            # would tell a caller what to change. Counted by client
            # (Limits#passkey_counted) before anything is spent.
            def sign_in
                identity = limits.passkey_counted do
                    signed_in_as(ceremony.credential)
                end
                sesam_request.refuse(403, :passkey_refused) unless identity
                limits.tries_forgotten!(identity.name)
                part(SecondRoutes)
                    .signed_in_or_second!(identity, refused: :passkey_refused)
            end

            private

            # The identity of the user `credential` signs in (Identity,
            # read in the transaction that verified it), nil for none;
            # the ceremony's challenge spent in the store its passkeys
            # are read from.
            def signed_in_as(credential)
                passkey = passkey_sign_in!
                store do |store|
                    store.transaction { verified(passkey, credential, store) }
                end
            end

            # The identity `credential` verifies as, in `store`.
            def verified(passkey, credential, store)
                challenge = ceremony.recalled!("sign_in")
                name = passkey.authenticate!(credential, challenge,
                                             sesam.passkeys_in(store),
                                             stored: true)
                name && sesam.users_in(store).identity(name, how: "passkey")
            end
        end
    end
end
