# frozen_string_literal: true

module Sesam
    module Web
        # Passkeys as a proof besides a sign-in: an assertion of the
        # caller's own confirming a change (sesam_confirm!) where a
        # list names passkey (Settings#confirms), its user verified, or
        # completing a sign-in as its second proof (SecondRoutes,
        # Settings#second), the device enough. Part of
        # PasskeyRoutes, whose passkeys and Passkey it reads.
        module PasskeyProof
            # The options to confirm the caller (sesam_confirm!) with
            # a passkey of their own, its user verified: offered the
            # ids of those that can confirm (discoverable, as
            # Proofs::Passkey#usable? counts them: a security key
            # verifies no user), a ceremony of theirs alone. Open wherever a
            # Passkey is given, which is where a list names passkey
            # (Settings::WayChecks#passkey_of), and whatever names it
            # confirms; 404 passkey_off where none is, 403 passkey_none
            # where the caller has none that can (#confirming_ids).
            def confirm_challenge
                name = sesam_request.user!
                passkey!
                options = passkey!.authentication(allow: confirming_ids(name))
                ceremony.remember(options.challenge, "confirm", name)
                answer(options.as_json)
            end

            # Whether the body asks a passkey its authenticator stores
            # (`discoverable` not false); 404 security_key_off for a
            # security key where Settings#second names no passkey: it
            # proves possession alone, which signs no one in and
            # confirms nothing, so it would serve for nothing.
            def discoverable!
                discoverable = sesam_request.body["discoverable"] != false
                key_served! unless discoverable
                discoverable
            end

            # 404 security_key_off where Settings#second names no
            # passkey: a security key would serve for nothing
            # (#discoverable!), asked for or answered.
            def key_served!
                return if sesam.second.include?(own_proof.kind)
                sesam_request.refuse(404, :security_key_off, "discoverable")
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

            # The options asking possession of one of `name`'s passkeys.
            def possession_of(name)
                ids = passkey_keys { it.of(name).map(&:id) }
                passkey!.possession(allow: ids)
            end

            # The ids of `name`'s passkeys that can confirm; 403
            # passkey_none where there is none: an empty allow-list
            # would ask a browser for any passkey it holds.
            def confirming_ids(name)
                ids = passkey_keys do |keys|
                    keys.of(name).select(&:discoverable).map(&:id)
                end
                sesam_request.refuse(403, :passkey_none) if ids.empty?
                ids
            end
        end
    end
end
