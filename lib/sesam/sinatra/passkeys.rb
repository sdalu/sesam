# frozen_string_literal: true

module Sesam
    module Sinatra
        # Passkeys (Sesam::Passkey) as requests: signing in with one, and
        # the ones a user keeps. Each ceremony is two calls: this side says
        # what to sign, the authenticator signs, this side checks; the
        # challenge between them rides in a signed cookie
        # (Session#challenge_cookie). Signing in is open (OPEN);
        # registering with an invitation is Invitations'. The rest is a
        # user's, signed in.
        module Passkeys
            def self.registered(app)
                app.helpers Helpers, Ceremonies
                app.post("/session/challenge") { sign_in_options }
                app.post("/session") { sign_in }
                app.get("/passkeys") { passkeys_read }
                app.post("/passkeys/challenge") { registration_options }
                app.post("/passkeys") { passkey_add }
                app.delete("/passkeys/:id") { passkey_remove }
                app.post("/session/confirm/challenge") { confirm_challenge }
            end

            # A registration's ceremony, by whether the authenticator
            # stores the credential (Passkey#registration_for).
            REGISTER = { true => "register", false => "register_key" }.freeze

            # What the routes above call.
            module Helpers
                def sign_in_options
                    options = passkey_sign_in!.authentication
                    remember(options.challenge, "sign_in")
                    answer(options.as_json)
                end

                # The assertion: a user back means the signature verified,
                # for a credential registered here, over the challenge set.
                # Which of those failed is not said: it would tell a caller
                # what to change.
                def sign_in
                    credential = ceremony
                    name = passkey_keys do |keys|
                        passkey_sign_in!.authenticate!(credential,
                                                       recalled!("sign_in"),
                                                       keys)
                    end
                    sesam_refuse(403, :passkey_refused) unless name
                    tries_forgotten!(name)
                    sesam_signed_in_or_second!(name, "passkey")
                end

                # The options to confirm the caller (sesam_confirm!) with
                # a passkey of their own, its user verified: offered
                # their ids, a ceremony of theirs alone. 404 where a
                # passkey is no proof here (Settings#proofs).
                def confirm_challenge
                    name = named!
                    passkey_proof!
                    ids = passkey_keys { it.of(name).map(&:id) }
                    options = passkey!.authentication(
                        allow: ids, user_verification: "required"
                    )
                    remember(options.challenge, "confirm", name)
                    answer(options.as_json)
                end

                def passkeys_read
                    name = named!(proof: false)
                    answer(passkey_keys { it.of(name) }.map do |key|
                        { id: key.id, label: key.label,
                          discoverable: key.discoverable,
                          created_at: key.created_at.xmlschema(3) }
                    end)
                end

                # A passkey is a way in: confirmed as a password change
                # is (sesam_confirm!), here, before the authenticator
                # makes one that could not be registered. The ceremony is
                # this caller's alone. `discoverable` false in the body
                # registers a security key, offered by its id.
                def registration_options
                    name = sesam_confirm!(session_body)
                    discoverable = session_body["discoverable"] != false
                    options = passkey_keys do |keys|
                        passkey!.registration_for(name, keys, discoverable:)
                    end
                    remember(options.challenge, REGISTER[discoverable], name)
                    answer(options.as_json)
                end

                def passkey_add
                    name = named!
                    id = registered(name, ceremony, session_body["label"])
                    sesam_notify(name, :passkey)
                    status(201)
                    answer({ id: })
                end

                # Confirmed as an addition is (the body's current). The
                # last one may go too: an invitation still brings its user
                # back.
                def passkey_remove
                    name = sesam_confirm!(session_body)
                    id = params["id"].to_s
                    kept = passkey_written(name) do |keys|
                        unless keys.find(name, id)
                            sesam_refuse(404, :passkey_unknown, "id")
                        end
                        keys.remove(name, id)
                    end
                    sesam_notify(name, :passkey_removed)
                    answer({ remaining: kept.size })
                end

                private

                # 404 where passkeys are not offered: to a caller, a
                # feature not offered is a route that is not there.
                def passkey!
                    sesam.passkey || sesam_refuse(404, :passkeys_off)
                end

                def passkey_proof!
                    return passkey! if sesam.proofs.include?("passkey")
                    sesam_refuse(404, :passkeys_off)
                end

                # The Passkey, where passkeys are a way in: kept only as
                # a proof (Settings#proofs), they sign no one in, nor
                # spend an invitation.
                def passkey_sign_in!
                    return passkey! if sesam.accept.include?("passkey")
                    sesam_refuse(404, :passkeys_off)
                end

                # The id the authenticator's answer registers, told the
                # application; 422 for an answer that does not verify.
                def registered(name, credential, label)
                    kind, challenge = recalled_as!(REGISTER.values, name)
                    discoverable = REGISTER.key(kind)
                    passkey_written(name) do |keys|
                        passkey!.register!(name, credential, challenge, keys,
                                           label:, discoverable:)
                    end
                rescue *Sinatra.unverified
                    sesam_refuse(422, :passkey_not_registered, "credential")
                end

                def passkey_keys
                    sesam.store { yield sesam.passkeys_in(it) }
                end

                # The block's change to `name`'s passkeys, told the
                # application in its transaction.
                def passkey_written(name)
                    sesam.store do |store|
                        store.transaction do
                            result = yield sesam.passkeys_in(store)
                            sesam_changed(name, store)
                            result
                        end
                    end
                end
            end
        end
    end
end
