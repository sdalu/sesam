# frozen_string_literal: true

module Sesam
    module Web
        # The challenge of the passkey a recovery link asks at its spend
        # (InviteSecond, Proofs::Passkey#guards_invitation?), for
        # InviteRoutes, which includes it: a ceremony of its own
        # (Proofs::Passkey::INVITATION), apart from the one registering
        # a passkey.
        module InviteKey
            # The options to sign it with a passkey of the invitation's
            # user: their ids offered, possession enough, as at a second
            # step; 403 passkey_none where the invitation asks none (its
            # user holds none, or no second step asks one): an empty
            # allow-list would ask a browser for any passkey it holds.
            # The invitation stays open.
            def invite_key_options
                invite = invited!
                kind = Proofs::Passkey.kind
                unless part(InviteSecond).kinds(invite).include?(kind)
                    sesam_request.refuse(403, :passkey_none)
                end
                options = possession_for(invite.user)
                ceremony.remember(options.challenge,
                                  Proofs::Passkey::INVITATION, invite.user)
                answer(options.as_json)
            end

            private

            def possession_for(name)
                passkeys = part(PasskeyRoutes)
                ids = passkeys.passkey_keys { it.of(name).map(&:id) }
                passkeys.passkey!.possession(allow: ids)
            end
        end
    end
end
