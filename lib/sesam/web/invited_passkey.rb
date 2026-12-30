# frozen_string_literal: true

module Sesam
    module Web
        # An invitation spent on a passkey (InviteRoutes, which includes
        # it): the options to register one, then the answer, each answer
        # spending its ceremony once, a refused one alone.
        module InvitedPasskey
            # The options to register a passkey for the invitation's
            # user, where it may add one (#passkey_unheld!); the
            # invitation stays open.
            def invited_options
                invite = invited!
                part(InviteSecond).available!(invite)
                store { passkey_unheld!(invite, it) }
                options = registration_invited(invite)
                ceremony.remember(options.challenge, "invited", invite.user)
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
                spent = e.code == :second_refused
                sesam_request.owning(e) { invited_spent_alone! if spent }
                raise
            end

            private

            # The options for the user of `invite`, their passkeys
            # excluded where its spend keeps them (Settings#drops?).
            def registration_invited(invite)
                excluding = !sesam.drops?(:passkeys, invite)
                passkeys = part(PasskeyRoutes)
                passkeys.passkey_keys do |keys|
                    passkeys.passkey_sign_in!
                            .registration_for(invite.user, keys, excluding:)
                end
            end

            # The invitation spent on the passkey the answer registers,
            # where passkeys sign in (404 passkey_off first, before the
            # token is looked up or a proof beside it counted) and it
            # may add one (#passkey_unheld!, before the proofs it asks:
            # InviteSecond); its user. A passkey registered meanwhile
            # withdraws the link (Users::Account#ways_changed!).
            def invited_registration(credential, label)
                passkey = part(PasskeyRoutes).passkey_sign_in!
                invite = invited!
                @invited = invite.user
                store { passkey_unheld!(invite, it) }
                accepted(:passkey_added) do |store, user|
                    keys = sesam.passkeys_in(store, guarded: true)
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

            # A recovery link adds no passkey while its user holds one
            # a second step asks (Settings#second, a security key
            # included), read in `store`: a passkey signs in alone, and
            # the mailbox would stand in for the password and the key.
            # 403 recovery_passkey_held, the link left for a password;
            # an administrator's invitation is the way to replace one.
            def passkey_unheld!(invite, store)
                proof = Proofs::Passkey.new
                return unless invite.recovery &&
                              sesam.second.include?(proof.kind) &&
                              proof.usable?(invite.user, store, :second, sesam)
                sesam_request.refuse(403, :recovery_passkey_held)
            end

            # An answer refused spends its ceremony on its own, as a
            # registration's does, so that its cookie cannot try again;
            # the invitation stays open, unless the refusal ran out its
            # guesses: the user is the one read before (#invited_registration),
            # since a withdrawn invitation names nobody. Where none is open
            # any more (Ceremony#spent_alone), the refusal stands as it is.
            def invited_spent_alone!
                user = @invited || with_users { it.invitation(token) }&.user
                ceremony.spent_alone(["invited"], user) if user
            end
        end
    end
end
