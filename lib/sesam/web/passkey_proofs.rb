# frozen_string_literal: true

module Sesam
    module Web
        # Passkeys as a proof (Settings#proofs) besides a way in: an
        # assertion of the caller's own confirming a change
        # (sesam_confirm!), its user verified, or completing a sign-in
        # as its second proof (Second), the device enough.
        module PasskeyProofs
            def self.registered(app)
                app.helpers Helpers
                app.post("/session/confirm/challenge") { confirm_challenge }
            end

            # What the route above, Confirm and Second call.
            module Helpers
                # The options to confirm the caller (sesam_confirm!) with
                # a passkey of their own, its user verified: offered
                # their ids, a ceremony of theirs alone. 404 where a
                # passkey is no proof here (Settings#proofs).
                def confirm_challenge
                    name = sesam_request.user!
                    passkey_proof!
                    ids = passkey_keys { it.of(name).map(&:id) }
                    options = passkey!.authentication(
                        allow: ids, user_verification: "required"
                    )
                    ceremony.remember(options.challenge, "confirm", name)
                    answer(options.as_json)
                end

                private

                # Whether `credential` is an assertion of a passkey of `name`'s,
                # over the challenge their `purpose` ceremony was given; for a
                # confirmation, the authenticator having verified its user:
                # the device alone is what a browser left open already is.
                # In `store` where one is held open.
                def sesam_passkey_holds?(name, credential, purpose, store = nil)
                    return false unless credential.is_a?(Hash)
                    challenge = ceremony.recalled!(purpose, name)
                    passkey_keys(store) do |keys|
                        passkey!.authenticate!(
                            credential, challenge, keys,
                            user_verification: purpose == "confirm"
                        )
                    end == name
                end

                # 404 where a passkey is no proof here.
                def passkey_proof!
                    return passkey! if sesam.proofs.include?("passkey")
                    sesam_request.refuse(404, :passkeys_off)
                end
            end
        end
    end
end
