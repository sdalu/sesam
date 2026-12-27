# frozen_string_literal: true

module Sesam
    module Web
        # Passkeys (Sesam::Passkey) as requests: signing in with one, and
        # the ones a user keeps. Each ceremony is two calls: this side says
        # what to sign, the authenticator signs, this side checks; the
        # challenge between them rides in a ceremony cookie
        # (Ceremony). Signing in is open to all;
        # registering with an invitation is InviteRoutes'. The rest is a
        # user's, signed in. A passkey as a proof is PasskeyProof's.
        class PasskeyRoutes < Part
            include PasskeyProof

            ROUTES = [Route.open_to_all(:post, "/session/challenge",
                                        :sign_in_options),
                      Route.open_to_all(:post, "/session", :sign_in),
                      Route.new(:get, "/passkeys", :passkeys_read),
                      Route.new(:post, "/passkeys/challenge",
                                :registration_options),
                      Route.new(:post, "/passkeys", :passkey_add),
                      Route.new(:delete, "/passkeys/:id", :passkey_remove),
                      Route.new(:post, "/session/confirm/challenge",
                                :confirm_challenge)].freeze

            # A registration's ceremony, by whether the authenticator
            # stores the credential (Passkey#registration_for).
            REGISTER = { true => "register", false => "register_key" }.freeze

            # A passkey alone signs in only where its authenticator
            # verifies its user (a PIN, a finger): a device merely
            # touched proves who holds it, not who they are.
            def sign_in_options
                options = passkey_sign_in!.authentication
                ceremony.remember(options.challenge, "sign_in")
                answer(options.as_json)
            end

            # The assertion: a user back means the signature verified,
            # for a credential registered here, over the challenge set,
            # its user verified. Which of those failed is not said: it
            # would tell a caller what to change.
            def sign_in
                identity = signed_in_as(ceremony.credential)
                sesam_request.refuse(403, :passkey_refused) unless identity
                limits.tries_forgotten!(identity.name)
                part(SecondRoutes).signed_in_or_second!(identity)
            end

            # The caller's passkeys, where passkeys are offered at all
            # (#passkey!).
            def passkeys_read
                passkey!
                name = sesam_request.user!(proof: false)
                answer(passkey_keys { it.of(name) }.map do |key|
                    { id: key.id, label: key.label,
                      discoverable: key.discoverable,
                      created_at: key.created_at.xmlschema(3) }
                end)
            end

            # A passkey is a way in: confirmed as a password change
            # is (Confirm#way_in_caller!), here, before the authenticator
            # makes one that could not be registered. The ceremony is
            # this caller's alone. `discoverable` false in the body
            # registers a security key, offered by its id.
            def registration_options
                name = confirm.way_in_caller!(sesam_request.body)
                discoverable = sesam_request.body["discoverable"] != false
                options = passkey_keys do |keys|
                    passkey!.registration_for(name, keys, discoverable:)
                end
                ceremony.remember(options.challenge, REGISTER[discoverable],
                                  name)
                answer(options.as_json)
            end

            def passkey_add
                name = sesam_request.session_user!
                id = registered(name, ceremony.credential,
                                sesam_request.body["label"])
                sesam_notify(name, :passkey_added)
                status(201)
                answer({ id: })
            end

            # Confirmed as an addition is (the body's current), once
            # the passkey is found: a change that cannot be made spends
            # no proof. The last one may go too: an invitation still
            # brings its user back.
            def passkey_remove
                passkey!
                id = params["id"].to_s
                name = sesam_request.session_user!
                passkey_keys { passkey_known!(it, name, id) }
                kept = passkey_removed(id)
                sesam_notify(name, :passkey_removed)
                answer({ remaining: kept.size })
            end

            # The passkeys, in `store` where the caller holds one open
            # (a confirmation's: a store that is a lock is taken
            # once), else in one opened for them.
            def passkey_keys(store = nil)
                in_store(store) { yield sesam.passkeys_in(it) }
            end

            # 404 where passkeys are not offered: to a caller, a
            # feature not offered is a route that is not there.
            def passkey!
                sesam.passkey || sesam_request.refuse(404, :passkey_off)
            end

            # The Passkey, where passkeys are a way in: kept only as
            # a proof (Settings#proofs), they sign no one in, nor
            # spend an invitation.
            def passkey_sign_in!
                return passkey! if sesam.accept.include?("passkey")
                sesam_request.refuse(404, :passkey_off)
            end

            private

            # The identity of the user `credential` signs in (Identity,
            # read in the transaction that verified it), nil for none;
            # the ceremony's challenge spent in the store its passkeys
            # are read from.
            def signed_in_as(credential)
                passkey = passkey_sign_in!
                sesam.store do |store|
                    store.transaction { verified(passkey, credential, store) }
                end
            end

            # The identity `credential` verifies as, in `store`.
            def verified(passkey, credential, store)
                challenge = ceremony.recalled!("sign_in", "", store)
                name = passkey.authenticate!(credential, challenge,
                                             sesam.passkeys_in(store),
                                             stored: true)
                name && sesam.users_in(store).identity(name, how: "passkey")
            end

            # The passkeys kept once the caller's `id` is removed,
            # confirmed in the same Change (Confirm#changed!).
            def passkey_removed(id)
                confirm.changed!(sesam_request.body,
                                 :passkey_removed) do |name, store|
                    keys = sesam.passkeys_in(store)
                    passkey_known!(keys, name, id)
                    keys.remove(name, id)
                end
            end

            # 404 passkey_unknown where `name` has no passkey `id`
            # among `keys`.
            def passkey_known!(keys, name, id)
                return if keys.find(name, id)
                sesam_request.refuse(404, :passkey_unknown, "id")
            end

            # The id the authenticator's answer registers, told the
            # application; 422 for an answer that does not verify. The
            # ceremony is spent once, whatever the answer: in the
            # Change it proves, so that a change refused or rolled back
            # leaves it as it was; for an answer refused, in a
            # transaction of its own, so that its cookie, saved, cannot
            # try again.
            def registered(name, credential, label)
                passkey_written(name) do |keys, store|
                    kind, challenge = ceremony.recalled_as!(REGISTER.values,
                                                            name, store)
                    passkey!.register!(name, credential, challenge, keys,
                                       label:,
                                       discoverable: REGISTER.key(kind))
                end
            rescue *Web.unverified
                ceremony.spent_alone!(REGISTER.values, name)
                sesam_request.refuse(422, :passkey_not_registered, "credential")
            end

            # The block's change to `name`'s passkeys (given them and
            # the store), a Change (Change#commit).
            def passkey_written(name)
                change(name, :passkey_added) { yield sesam.passkeys_in(it), it }
            end
        end
    end
end
