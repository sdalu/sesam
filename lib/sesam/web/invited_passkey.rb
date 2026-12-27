# frozen_string_literal: true

module Sesam
    module Web
        # An invitation spent on a passkey (InviteRoutes, which includes
        # it): the options to register one, then the answer, each answer
        # spending its ceremony once, a refused one alone.
        module InvitedPasskey
            # The options to register a passkey for the invitation's
            # user; the invitation stays open.
            def invited_options
                name = invited!.user
                passkeys = part(PasskeyRoutes)
                options = passkeys.passkey_keys do |keys|
                    passkeys.passkey_sign_in!.registration_for(name, keys)
                end
                ceremony.remember(options.challenge, "invited", name)
                answer(options.as_json)
            end

            # The invitation spent on the passkey registered; one that
            # does not verify, or a wrong second proof beside it
            # (InviteSecond), leaves it open, the ceremony spent alone.
            def invited_passkey
                name = invited_registration(ceremony.credential,
                                            sesam_request.body["label"])
                status(201)
                answer({ name: })
            rescue *Web.unverified, Passkeys::Taken => e
                invited_unverified!(e)
            rescue Refused => e
                invited_spent_alone! if e.code == :second_refused
                raise
            end

            private

            # The invitation spent on the passkey the answer registers;
            # its user.
            def invited_registration(credential, label)
                accepted(:passkey_added) do |store, user|
                    keys = sesam.passkeys_in(store, guarded: true)
                    passkey = part(PasskeyRoutes).passkey_sign_in!
                    challenge = ceremony.recalled!("invited", user)
                    passkey.register!(user, credential, challenge, keys,
                                      label:)
                end
            end

            # An answer that does not verify, or whose credential id is
            # registered already (`error`): 422, its ceremony spent alone
            # (#invited_spent_alone!).
            def invited_unverified!(error)
                invited_spent_alone!
                part(PasskeyRoutes).unregistered!(error)
            end

            # An answer refused spends its ceremony on its own, as a
            # registration's does, so that its cookie cannot try again;
            # the invitation stays open.
            def invited_spent_alone!
                user = with_users { it.invitation(token) }&.user
                ceremony.spent_alone!(["invited"], user) if user
            end
        end
    end
end
