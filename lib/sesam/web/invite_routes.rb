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
            include InvitedPasskey
            include InviteKey

            ROUTES = [Route.open_to_all(:post, "/session/invite/check",
                                        :invitation_read),
                      Route.open_to_all(:post, "/session/invite",
                                        :invitation_accept),
                      Route.open_to_all(:post, "/session/invite/challenge",
                                        :invited_options),
                      Route.open_to_all(:post, "/session/invite/passkey",
                                        :invited_passkey),
                      Route.open_to_all(:post, "/session/invite/key/challenge",
                                        :invite_key_options)].freeze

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
                part(SessionRoutes).passwords_kept!
                password = part(SessionRoutes).new_password
                digest = digested(password)
                name = accepted(:password_set) do |store, user|
                    sesam.users_in(store, guarded: true)
                         .password!(user, password, digest:)
                end
                answer({ name: })
            end

            # The block, a lookup by the body's token, counted by
            # address (Limits#counted): nil or false for none
            # found, kept counted.
            def lookup_counted(&)
                counts = {
                    limits.lookup_key => sesam.limits.lookups_by_peer
                }
                limits.counted(counts, &)
            end

            def token = sesam_request.body["token"].to_s

            private

            # The open invitation the token is; a lookup that fails
            # counted by address, and refused alike.
            def invited!
                sesam_request.acting_for!(:invitation)
                lookup_counted { opened } || closed!
            end

            # The open invitation the token is (#open_in), which the
            # request acts for its user by; nil for none.
            def opened
                invite = with_users { open_in(it) } or return nil
                sesam_request.acting_for!(:invitation, user: invite.user)
                invite
            end

            # The open invitation the token is in `users`, nil for none:
            # one whose issuer has no policy now opens nothing
            # (Settings#policy?), before any proof guarding it is asked:
            # a recovery link where recovery is off, an administrator's
            # invitation kept from before where sign_in is empty.
            def open_in(users)
                invite = users.invitation(token)
                invite if invite && sesam.policy?(invite)
            end

            # Spends the invitation, the block (given the store and
            # its user) in the same transaction, after what they had is
            # dropped where the policy of its issuer says (an
            # administrator's, a recovery link's: Settings#policy):
            # their other sessions end where it says, and the
            # application is told, all one Change of the change's kind
            # `kind`. The
            # user; a refusal of the block's (a password too short), a
            # 422; a reset the application rolls back (store.rollback!
            # in changed), a 409, the invitation still open.
            # Their failed sign-ins are forgotten once the spend is
            # kept, not inside it: a transaction rolled back leaves the
            # throttle as it was.
            # What a refusal leaves (InviteSecond#refusal_kept!) is its
            # own (Request#owning).
            def accepted(kind, &)
                kept = false
                left = -> { part(InviteSecond).refusal_kept!(token, kept:) }
                sesam_request.cleaned(left) do
                    name = counted_spent(kind, &) || closed!
                    kept = true
                    limits.tries_forgotten_everywhere!(name)
                    limits.second_forgotten_everywhere!(name)
                    name
                end
            end

            # The invitation spent (#spent), counted; a user's refusal
            # (Users::Error) sesam's.
            def counted_spent(kind, &)
                lookup_counted { spent(kind, &) }
            rescue Users::Error => e
                part(SessionRoutes).users_refused!(e)
            end

            # The invitation spent, in the Change of its user, which
            # records the proofs it took (InviteSecond#held!);
            # its user, nil for none open. One spent meanwhile is
            # closed, the change refused with nothing kept.
            def spent(kind)
                sesam_request.acting_for!(:invitation)
                invite = opened or return nil
                change(invite.user, kind) do |store, change|
                    second_recorded!(invite, store, change)
                    users = sesam.users_in(store, guarded: true)
                    users.accept_invitation(token) do |user, spent|
                        spend(store, users, spent) { yield store, user }
                    end || closed!
                end
            end

            # The proofs the invitation took besides its token, each it
            # asks (InviteSecond#held!), checked in its spend's
            # transaction and recorded on its Change for changed.
            def second_recorded!(invite, store, change)
                part(InviteSecond).held!(invite, store)
                                  .each { change.proved(it) }
            end

            # `password` hashed, outside the spend's transaction, once
            # the invitation is found open (#invited!, counted), the
            # password acceptable and the proofs the spend asks given
            # (InviteSecond#given!): an open route spends no scrypt on a
            # token that opens nothing, on a caller refused for too
            # many, nor on a spend sure to be refused. The spend finds
            # it again (#spent).
            def digested(password)
                invite = invited!
                refusal = Password.refusal(password)
                part(SessionRoutes).password_refused!(refusal) if refusal
                part(InviteSecond).given!(invite)
                Password.digest(password)
            end

            # What sesam says of `invite` read: whose, until when, whether
            # they have a password, and what the page compares and offers.
            def said_of(invite)
                password = with_users { sesam.password?(invite.user, it) }
                { name: invite.user,
                  expires_at: invite.expires_at.xmlschema(3),
                  password:, origin: sesam.passkey&.origin,
                  sign_in: sesam.invited_ways,
                  second: part(InviteSecond).kinds(invite) }
            end

            # Each kind's reset (Proof#reset), then the API keys', the
            # one reset of no proof kind: a key is a credential a caller
            # holds, not a proof a body gives.
            def spend(store, users, invite)
                user = invite.user
                Proofs::ALL.each { it.new.reset(invite, store, sesam) }
                store.delete(:user_keys, user:) if sesam.drops?(:keys, invite)
                yield
                users.end_sessions!(user) if sesam.ends_sessions?(invite)
            end

            def closed!
                sesam_request.refuse(404, :invitation_closed, "token")
            end
        end
    end
end
