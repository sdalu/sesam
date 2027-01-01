# frozen_string_literal: true

module Sesam
    module Web
        # Passkeys (Sesam::Passkey) as requests: signing in with one, and
        # the ones a user keeps. Each ceremony is two calls: this side says
        # what to sign, the authenticator signs, this side checks; the
        # challenge between them rides in a ceremony cookie
        # (Ceremony). Signing in is open to all;
        # registering with an invitation is InviteRoutes'. The rest is a
        # user's, signed in. Signing in is PasskeySignIn's, a passkey as
        # a proof PasskeyProof's.
        class PasskeyRoutes < Part
            include PasskeyProof
            include PasskeySignIn

            ROUTES = [Route.open_to_all(:post, "/session/challenge",
                                        :sign_in_options),
                      Route.open_to_all(:post, "/session", :sign_in),
                      Route.new(:get, "/passkeys", :passkeys_read),
                      Route.new(:post, "/passkeys/challenge",
                                :registration_options),
                      Route.new(:post, "/passkeys", :passkey_add),
                      Route.new(:delete, "/passkeys/:id", :passkey_remove),
                      Route.new(:post, "/session/confirm/challenge",
                                :confirm_challenge),
                      Route.open_to_all(:post, "/session/second/challenge",
                                        :second_challenge)].freeze

            # A registration's ceremony, by whether the authenticator
            # stores the credential (Passkey#registration_for).
            REGISTER = { true => "register", false => "register_key" }.freeze

            # The caller's passkeys, where passkeys are offered at all
            # (#passkey!).
            def passkeys_read
                passkey!
                name = sesam_request.user!(proof: false)
                answer(passkey_keys { it.of(name) }.map do |key|
                    { id: key.id, label: key.label,
                      discoverable: key.discoverable,
                      created_at: key.created_at.xmlschema(3),
                      used_at: key.used_at&.xmlschema(3) }
                end)
            end

            # A passkey is a way in: confirmed as a password change
            # is (Confirm#way_in_caller!), here, before the authenticator
            # makes one that could not be registered. The ceremony is
            # this caller's alone. `discoverable` false in the body
            # registers a security key, offered by its id. With passkeys
            # off, or a security key asked where it serves for nothing
            # (PasskeyProof#discoverable!), 404 before the confirmation
            # is checked or spent.
            def registration_options
                passkey!
                discoverable = discoverable!
                name = confirm.way_in_caller!(sesam_request.body,
                                              :passkey_added)
                answer(registration_begun(name, discoverable).as_json)
            end

            # With passkeys off, 404 before anything is read.
            def passkey_add
                passkey!
                name = sesam_request.session_user!
                id = registered(name, ceremony.credential,
                                sesam_request.body["label"])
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
                answer({ remaining: kept.size })
            end

            # The passkeys, in the request's store (Request#store).
            def passkey_keys
                store { yield sesam.passkeys_in(it) }
            end

            # 404 where passkeys are not offered: to a caller, a
            # feature not offered is a route that is not there.
            def passkey!
                sesam.passkey || sesam_request.refuse(404, :passkey_off)
            end

            # The Passkey, where passkeys are a way in (Settings#sign_in):
            # kept only as a proof (Settings#second, #confirm_only), they
            # sign no one in, nor spend an invitation.
            def passkey_sign_in!
                return passkey! if sesam.sign_in.include?("passkey")
                sesam_request.refuse(404, :passkey_off)
            end

            # 422 for a registration refused with `error`:
            # passkey_registered for a credential id registered already
            # (Passkeys::Taken), passkey_not_registered for an answer
            # that does not verify.
            def unregistered!(error)
                if error.is_a?(Passkeys::Taken)
                    sesam_request.refuse(422, :passkey_registered, "credential")
                end
                sesam_request.refuse(422, :passkey_not_registered, "credential")
            end

            private

            # The registration options for `name`, their ceremony
            # remembered, bound to the generations the confirmation held
            # (Confirm#confirmed_gens) and carrying it (Confirm#confirmed).
            def registration_begun(name, discoverable)
                options = passkey_keys do |keys|
                    passkey!.registration_for(name, keys, discoverable:)
                end
                ceremony.remember(options.challenge, REGISTER[discoverable],
                                  name, gens: confirm.confirmed_gens,
                                        proved: confirm.confirmed)
                options
            end

            # The passkeys kept once the caller's `id` is removed,
            # confirmed in the same Change (Confirm#changed!).
            def passkey_removed(id)
                confirm.changed!(sesam_request.body,
                                 :passkey_removed) do |name, store|
                    keys = sesam.passkeys_in(store, guarded: true)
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
            # application; 422 for an answer that does not verify, or
            # whose credential id is registered already. The
            # ceremony is spent once, whatever the answer: in the
            # Change it proves, so that a change refused or rolled back
            # leaves it as it was; for an answer refused, in a
            # transaction of its own, so that its cookie, saved, cannot
            # try again. The Change records the confirmation the
            # ceremony carries. A security key's ceremony begun before
            # passkeys left Settings#second (a redeploy) stores nothing
            # (PasskeyProof#key_served!).
            def registered(name, credential, label)
                passkey_written(name) do |keys, change|
                    kind, challenge = recalled_proved!(name, change)
                    key_served! unless REGISTER.key(kind)
                    passkey!.register!(name, credential, challenge, keys,
                                       label:,
                                       discoverable: REGISTER.key(kind))
                end
            rescue *Web.unverified, Passkeys::Taken => e
                ceremony.spent_alone!(REGISTER.values, name)
                unregistered!(e)
            end

            # The registration ceremony kept for `name`, spent: its kind
            # and its challenge, the confirmation it carries recorded by
            # `change`; 422 ceremony_closed for one carrying none.
            def recalled_proved!(name, change)
                kind, data = ceremony.recalled_as!(REGISTER.values, name)
                proved, challenge = CarriedProof.unwrap(data) ||
                                    ceremony.ceremony_closed!
                change.proved(proved)
                [kind, challenge]
            end

            # The block's change to `name`'s passkeys (given them and
            # the Change), a Change (Change#commit).
            def passkey_written(name)
                change(name, :passkey_added) do |store, change|
                    yield sesam.passkeys_in(store, guarded: true), change
                end
            end
        end
    end
end
