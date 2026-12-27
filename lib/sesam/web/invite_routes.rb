# frozen_string_literal: true

module Sesam
    module Web
        # What an invitation link does (Users#invite): the page reads whose
        # it is, then spends it on a password or a passkey, the token
        # standing for the session there is not yet. It signs no one in:
        # its user then signs in with what they set, their other sessions
        # ended. Open to all; lookups that fail are counted by
        # address.
        class InviteRoutes < Part
            # Lookups failed from one address a window.
            BY_LOOKUP = 20

            ROUTES = [Route.open_to_all(:post, "/session/invite/check",
                                        :invitation_read),
                      Route.open_to_all(:post, "/session/invite",
                                        :invitation_accept),
                      Route.open_to_all(:post, "/session/invite/challenge",
                                        :invited_options),
                      Route.open_to_all(:post, "/session/invite/passkey",
                                        :invited_passkey)].freeze

            # Whose invitation this is, without spending it: the page
            # greets them before they choose a password or a passkey.
            def invitation_read
                invite = invited!
                said = said_of(invite)
                answer(part(SessionRoutes).profiled(invite.user, said))
            end

            # Spends the invitation on a password (refused, it stays
            # open); signs no one in.
            def invitation_accept
                part(SessionRoutes).passwords!
                password = part(SessionRoutes).new_password
                name = accepted(:password_set) do |store, user|
                    sesam.users_in(store).password!(user, password)
                end
                sesam_notify(name, :password_set)
                answer({ name: })
            end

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
            # does not verify leaves it open.
            def invited_passkey
                name = invited_registration(ceremony.credential,
                                            sesam_request.body["label"])
                sesam_notify(name, :passkey_added)
                status(201)
                answer({ name: })
            rescue *Web.unverified
                invited_spent_alone!
                sesam_request.refuse(422, :passkey_not_registered,
                                     "credential")
            end

            # The block, a lookup by the body's token, counted by
            # address (Limits#sesam_counted): nil or false for none
            # found, kept counted.
            def lookup_counted(&)
                limits.sesam_counted({ lookup_key => BY_LOOKUP }, &)
            end

            def token = sesam_request.body["token"].to_s

            private

            # The invitation spent on the passkey the answer registers;
            # its user.
            def invited_registration(credential, label)
                accepted(:passkey_added) do |store, user|
                    keys = sesam.passkeys_in(store)
                    passkey = part(PasskeyRoutes).passkey_sign_in!
                    challenge = ceremony.recalled!("invited", user, store)
                    passkey.register!(user, credential, challenge, keys,
                                      label:)
                end
            end

            # An answer refused spends its ceremony on its own, as a
            # registration's does, so that its cookie cannot try again;
            # the invitation stays open.
            def invited_spent_alone!
                user = sesam.with_users { it.invitation(token) }&.user
                ceremony.spent_alone!(["invited"], user) if user
            end

            # The open invitation the token is; a lookup that fails
            # counted by address, and refused alike.
            def invited!
                invite = lookup_counted do
                    sesam.with_users { it.invitation(token) }
                end
                invite || closed!
            end

            # Spends the invitation, the block (given the store and
            # its user) in the same transaction, after the passkeys
            # they had are dropped where reset_passkeys says for the
            # invitation's kind (an administrator's, a recovery link's),
            # their app where reset_totp does, their API keys where
            # reset_keys does: their other sessions end where
            # reset_sessions says, and the
            # application is told, all one Change of `purpose`. The
            # user; a refusal of the block's (a password too short), a
            # 422; a reset the application rolls back (store.rollback!
            # in sesam_changed), a 409, the invitation still open.
            # Their failed sign-ins are forgotten once the spend is
            # kept, not inside it: a transaction rolled back leaves the
            # throttle as it was.
            def accepted(purpose, &)
                name = lookup_counted { spent(purpose, &) } || closed!
                limits.tries_forgotten_everywhere!(name)
                limits.sesam_second_forgotten_everywhere!(name)
                name
            rescue Users::Error => e
                part(SessionRoutes).password_refused!(e.said)
            end

            # The invitation spent, in the Change of its user; its user,
            # nil for none open. One spent meanwhile is closed, the
            # change refused with nothing kept.
            def spent(purpose)
                invite = sesam.with_users { it.invitation(token) } or
                    return nil
                change(invite.user, purpose) do |store|
                    users = sesam.users_in(store)
                    users.accept_invitation(token) do |user, spent|
                        spend(store, users, spent) { yield store, user }
                    end || closed!
                end
            end

            # What sesam says of `invite` read: whose, until when, whether
            # they have a password, and what the page compares and offers.
            def said_of(invite)
                password = sesam.with_users { it.password?(invite.user) }
                { name: invite.user,
                  expires_at: invite.expires_at.xmlschema(3),
                  password:, origin: sesam.passkey&.origin,
                  sign_in: sesam.accept.sign_in }
            end

            def spend(store, users, invite)
                user = invite.user
                Proofs::ALL.each { it.new.reset(invite, store, sesam) }
                if sesam.drops?(:reset_keys, invite)
                    store.delete(:user_keys, user:)
                end
                yield
                users.end_sessions!(user) if sesam.reset_sessions == "end"
            end

            def closed!
                sesam_request.refuse(404, :invitation_closed, "token")
            end

            def lookup_key = "invite:#{limits.sign_in_peer}"
        end
    end
end
