# frozen_string_literal: true

module Sesam
    module Web
        # What an invitation link does (Users#invite): the page reads whose
        # it is, then spends it on a password or a passkey, the token
        # standing for the session there is not yet. It signs no one in:
        # its user then signs in with what they set, their other sessions
        # ended. Open to all (OPEN); lookups that fail are counted by
        # address.
        module Invitations
            # Lookups failed from one address a window.
            BY_LOOKUP = 20

            def self.registered(app)
                app.helpers Helpers
                app.post("/session/invite/check") { invitation_read }
                app.post("/session/invite") { invitation_accept }
                app.post("/session/invite/challenge") { invited_options }
                app.post("/session/invite/passkey") { invited_passkey }
            end

            # What the routes above call.
            module Helpers
                # Whose invitation this is, without spending it: the page
                # greets them before they choose a password or a passkey.
                def invitation_read # rubocop:disable Metrics/AbcSize
                    invite = invited!
                    password = sesam.with_users { it.password?(invite.user) }
                    said = { name: invite.user,
                             expires_at: invite.expires_at.xmlschema(3),
                             password:, origin: sesam.passkey&.origin,
                             sign_in: sesam.accept.sign_in }
                    answer(part(SessionRoutes).profiled(invite.user, said))
                end

                # Spends the invitation on a password (refused, it stays
                # open); signs no one in.
                def invitation_accept
                    part(SessionRoutes).passwords!
                    password = part(SessionRoutes).new_password
                    name = accepted do |store, user|
                        sesam.users_in(store).password!(user, password)
                    end
                    sesam_notify(name, :password)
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
                    sesam_notify(name, :passkey)
                    status(201)
                    answer({ name: })
                rescue *Web.unverified
                    sesam_request.refuse(422, :passkey_not_registered,
                                         "credential")
                end

                private

                # The invitation spent on the passkey the answer registers;
                # its user.
                def invited_registration(credential, label)
                    accepted do |store, user|
                        keys = sesam.passkeys_in(store)
                        passkey = part(PasskeyRoutes).passkey_sign_in!
                        passkey.register!(user, credential,
                                          ceremony.recalled!("invited", user),
                                          keys, label:)
                    end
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
                # they had are dropped where reset_passkeys says, their
                # app where reset_second does, their API keys where
                # reset_keys does: their
                # other sessions end (but drop_keep_sessions), and the
                # application is told. The user; a refusal of the block's
                # (a password too short), a 422; a reset the application
                # rolls back (store.rollback! in sesam_changed), a 409,
                # the invitation still open. Their failed sign-ins are
                # forgotten once the spend is kept, not inside it: a
                # transaction rolled back leaves the throttle as it was.
                def accepted(&)
                    name = lookup_counted { spent(&) } || closed!
                    limits.tries_forgotten_everywhere!(name)
                    limits.sesam_second_forgotten_everywhere!(name)
                    name
                rescue Users::Error => e
                    refuse(422, e.said, "password")
                end

                # The invitation spent, in one transaction; its user, nil
                # for none open. One the transaction kept nothing of,
                # though its user was found, the application rolled back:
                # 409, nothing told and nothing forgotten.
                def spent
                    found = nil
                    name = sesam.store do |store|
                        users = sesam.users_in(store)
                        users.accept_invitation(token) do |user|
                            found = user
                            spend(store, users, user) { yield store, user }
                        end
                    end
                    change_refused! if found && name.nil?
                    name
                end

                def change_refused!
                    sesam_request.refuse(409, :change_refused)
                end

                def spend(store, users, user, &)
                    mode = sesam.reset_passkeys
                    sesam.passkeys_in(store).clear(user) unless mode == "keep"
                    if sesam.reset_second == "drop"
                        sesam.totps_in(store).remove(user)
                    end
                    if sesam.reset_keys == "drop"
                        store.delete(:user_keys, user:)
                    end
                    sessions = mode != "drop_keep_sessions"
                    part(SessionRoutes).reset!(store, users, user, sessions:, &)
                end

                def closed!
                    sesam_request.refuse(404, :invitation_closed, "token")
                end

                # The block, a lookup by the body's token, counted by
                # address (Limits#sesam_counted): nil or false for none
                # found, kept counted.
                def lookup_counted(&)
                    limits.sesam_counted({ lookup_key => BY_LOOKUP }, &)
                end

                def token = sesam_request.body["token"].to_s

                def lookup_key = "invite:#{limits.sign_in_peer}"
            end
        end
    end
end
