# frozen_string_literal: true

module Sesam
    module Web
        # A password as a proof (Proofs::Password#prover): what confirms
        # a change where its user has one. Part of SessionRoutes, whose
        # passwords it reads.
        module PasswordProof
            # Whether `current` is `name`'s password; 403
            # confirmation_required (saying by what) where it is no text.
            def holds?(name, current)
                unless current.is_a?(String)
                    sesam_request.refuse(403, :confirmation_required,
                                         "current", by: own_proof.kind)
                end
                with_users { it.password_match?(name, current) }
            end
        end
    end
end
