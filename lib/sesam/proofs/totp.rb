# frozen_string_literal: true

module Sesam
    class Proofs
        # An authenticator app's code (RFC 6238): a second proof, or
        # one confirming a change.
        class Totp < Proof
            KIND = "totp"
            ROLES = %i[second confirm].freeze

            # An app offered wants the Sesam::Totp that checks its codes.
            def wants(settings)
                "proofs: totp, and no totp given (a Sesam::Totp)" unless
                    settings.totp.is_a?(Sesam::Totp)
            end

            def field(_role) = "totp"

            def usable?(user, store) = !Totps.new(store).of(user).nil?

            def holds?(user, body, role, context)
                proved if context.totp_holds?(user, body[field(role)])
            end

            # An enrolment the reset keeps guards the invitation: a
            # mailbox alone would otherwise pass over it.
            def guards_invitation?(invite, settings)
                !settings.drops?(:reset_totp, invite)
            end

            # The enrolment, kept apart from the ways in, dropped by a
            # reset where Settings#reset_totp says for the invitation's
            # kind.
            def reset(invite, store, settings)
                return unless settings.drops?(:reset_totp, invite)
                Totps.new(store).remove(invite.user)
            end
        end
    end
end
