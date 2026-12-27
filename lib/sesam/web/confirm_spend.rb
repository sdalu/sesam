# frozen_string_literal: true

module Sesam
    module Web
        # A confirmation's proof (Confirm's) in two halves: checked before
        # the change's transaction (Proof#checked: a KDF, a signature,
        # holding no write lock), then spent inside it (Proof#spent!),
        # so that a proof is spent only with the change it confirmed.
        module ConfirmSpend
            # A proof checked, waiting to be spent (#spent_held!).
            Checked = Data.define(:proof, :bound, :checked)

            private

            # `name`'s proof checked (Proof#checked), as `given` holds it,
            # its tries bounded as it says (Proof#bound): a wrong one
            # refused with its refusal. One deferred whole is counted
            # where it is spent (#spent_held!).
            def confirmed_by!(name, proof, given)
                bound = proof.bound(:confirm)
                checked = limits.bounded(name, bound) do
                    proof.checked(name, given, :confirm, context)
                end
                refused!(proof, bound) unless checked
                Checked.new(proof:, bound:, checked:)
            end

            # What #checking held, spent in `store` (the change's
            # transaction): a fresh sign-in as it is; a proof by
            # Proof#spent!, refused with its refusal where it was spent
            # or moved meanwhile (or, deferred, is wrong, counted then).
            # A right one forgets the credential's failures (only its
            # owner gives one, so a slip before it locks nothing), and
            # the name's here, as a sign-in's are. The proof held
            # (Proof::Proved).
            def spent_held!(name, held, store)
                return held if held.is_a?(Proof::Proved)
                proof, bound, checked = held.to_h.values_at(:proof, :bound,
                                                            :checked)
                proved = spent_of(name, proof, bound, checked, store)
                refused!(proof, bound) unless proved
                limits.bound_forgotten!(name, bound)
                proved
            end

            def spent_of(name, proof, bound, checked, store)
                spend = -> { proof.spent!(checked, store, context) }
                return spend.call unless checked.is_a?(Proof::Deferred)
                limits.bounded(name, bound, &spend)
            end

            def context = ProofContext.new(sesam_request)
        end
    end
end
