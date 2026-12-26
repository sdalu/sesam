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

            # The enrolment, kept apart from the ways in, dropped by a
            # reset where Settings#reset_second says.
            def reset(user, store, settings)
                Totps.new(store).remove(user) if settings.reset_second == "drop"
            end
        end
    end
end
