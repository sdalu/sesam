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
        end
    end
end
