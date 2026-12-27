# frozen_string_literal: true

module Sesam
    module Web
        # What an invitation's spend takes besides its token: one of the
        # second proofs offered (Settings#proofs) that its user can give
        # and its reset keeps (Proof#guards_invitation?: an app's code
        # where reset_totp keeps the enrolment), given in the same body
        # and checked as a sign-in's second step checks it, spent once.
        # A mailbox alone (a recovery link) then sets no way in that
        # passes over the second proof the user set up.
        class InviteSecond < Part
            # The kinds `invite` asks, in their order; [] for none.
            def kinds(invite) = store { asked(invite, it) }.map(&:kind)

            # `invite` held by what it asks, in `store` (the spend's
            # transaction, which spends the proof with the invitation):
            # nothing given, 403 confirmation_required saying by what,
            # uncounted; a wrong one refused as at a second step
            # (Proof#bound), counted. The proof held (Proof::Proved),
            # nil where none is asked.
            def held!(invite, store)
                proofs = asked(invite, store)
                return if proofs.empty?
                body = sesam_request.body
                proof = proofs.find { !body[it.field(:second)].nil? } or
                    missing!(proofs)
                proved!(invite.user, proof)
            end

            private

            def asked(invite, store)
                sesam.proofs.select do |proof|
                    proof.guards_invitation?(invite, sesam) &&
                        proof.usable?(invite.user, store)
                end
            end

            def missing!(proofs)
                sesam_request.refuse(403, :confirmation_required,
                                     proofs.first.field(:second),
                                     by: proofs.map(&:kind).join(" "))
            end

            def proved!(name, proof)
                bound = proof.bound(:second)
                context = ProofContext.new(sesam_request)
                held = limits.bounded(name, bound) do
                    proof.holds?(name, sesam_request.body, :second, context)
                end
                held || sesam_request.refuse(403, bound.refusal)
            end
        end
    end
end
