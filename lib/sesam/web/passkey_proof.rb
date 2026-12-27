# frozen_string_literal: true

module Sesam
    module Web
        # Passkeys as a proof (Settings#proofs) besides a way in: an
        # assertion of the caller's own confirming a change
        # (sesam_confirm!), its user verified, or completing a sign-in
        # as its second proof (SecondRoutes), the device enough. Part of
        # PasskeyRoutes, whose passkeys and Passkey it reads.
        module PasskeyProof
            # The options to confirm the caller (sesam_confirm!) with
            # a passkey of their own, its user verified: offered
            # their ids, a ceremony of theirs alone. 404 where a
            # passkey is no proof here (Settings#proofs).
            def confirm_challenge
                name = sesam_request.user!
                passkey_proof!
                ids = passkey_keys { it.of(name).map(&:id) }
                options = passkey!.authentication(allow: ids)
                ceremony.remember(options.challenge, "confirm", name)
                answer(options.as_json)
            end

            # The options to sign the second proof (SecondRoutes) with a
            # passkey of the pending user's own: their ids offered, so a
            # key that stores none answers; possession is the proof, a
            # key verifying no user among them.
            def second_challenge
                identity, kinds = part(Pending).read!
                part(SecondRoutes).second_kind!(kinds, own_proof.kind)
                options = possession_of(identity.name)
                ceremony.remember(options.challenge, "second", identity.name)
                answer(options.as_json)
            end

            # Whether `credential` is an assertion of a passkey of `name`'s,
            # over the challenge their `purpose` ceremony was given; for a
            # confirmation, the authenticator having verified its user:
            # the device alone is what a browser left open already is.
            # In the request's store (Request#store).
            def holds?(name, credential, purpose)
                return false unless credential.is_a?(Hash)
                challenge = ceremony.recalled!(purpose, name)
                passkey_keys do |keys|
                    if purpose == "confirm"
                        passkey!.authenticate!(credential, challenge, keys)
                    else
                        passkey!.possessed!(credential, challenge, keys)
                    end
                end == name
            end

            # #holds? in two: the assertion verified against the record
            # and the challenge as read, writing nothing (before a
            # change's transaction): what #spent_held! spends, nil for an
            # answer refused.
            def checked(name, credential, purpose)
                return nil unless credential.is_a?(Hash)
                token, challenge = ceremony.recalled(purpose, name)
                found = passkey_keys do |keys|
                    passkey!.verified(credential, challenge, keys,
                                      user_verification: purpose == "confirm")
                end
                [purpose, token, found] if found&.user == name
            end

            # What #checked verified, spent (in the change's
            # transaction): the ceremony, then the counter's
            # compare-and-set; false where either moved meanwhile.
            def spent_held!(checked)
                purpose, token, found = checked
                ceremony.spent_now!(purpose, token) &&
                    !passkey_keys { passkey!.kept!(found, it) }.nil?
            end

            # A refused answer's `purpose` ceremony spent alone
            # (Ceremony#spent_alone!), where one is still open: the
            # refusal said stands.
            def refused_spent!(name, purpose)
                ceremony.spent_alone!([purpose], name)
            rescue Refused
                nil
            end

            private

            # 404 where a passkey is no proof here: passkey_off where no
            # Passkey is configured at all, passkey_not_offered where one
            # signs in but `proofs` does not offer it.
            def passkey_proof!
                passkey!
                offered!
            end

            # The options asking possession of one of `name`'s passkeys.
            def possession_of(name)
                ids = passkey_keys { it.of(name).map(&:id) }
                passkey!.possession(allow: ids)
            end
        end
    end
end
