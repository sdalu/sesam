# frozen_string_literal: true

module Sesam
    module Web
        # What an invitation's spend takes besides its token: a proof of
        # each kind its user holds that the spend keeps
        # (Proof#guards_invitation?: an app's code where the issuer's
        # policy keeps the enrolment, a recovery link's always), read
        # off what is stored, each given in the same body and checked
        # as a sign-in's second step checks it, spent once; one whose
        # kind no list names any more refuses the link
        # (#unverifiable!). A mailbox alone (a recovery link) then sets
        # no way in that passes over a second proof the user set up.
        # Wrong ones are counted by the invitation and by address,
        # never by the user's name: whoever holds the link cannot lock
        # its owner's sign-in; past second_by_try the invitation is
        # withdrawn (#withdrawn_if_guessed_out!), as a mailed code's
        # token is spent past its guesses.
        class InviteSecond < Part
            # The kinds `invite` asks, in their order; [] for none.
            def kinds(invite) = store { asked(invite, it) }.map(&:kind)

            # `invite` held by each proof it asks, in `store` (the
            # spend's transaction, which spends the proofs with the
            # invitation): any not given, 403 confirmation_required
            # saying by what, uncounted; a wrong one refused as at a
            # second step (Proof#bound), counted by the invitation. The
            # proofs held (Proof::Proved), in order; [] where none is
            # asked.
            def held!(invite, store)
                proofs = asked(invite, store)
                body = sesam_request.body
                missing = proofs.select { body[it.field(:second)].nil? }
                missing!(missing) if missing.any?
                proofs.map { proved!(invite, it) }
            end

            # The invitation `token` is withdrawn where its wrong
            # proofs ran out (#held!): in the store, outside the
            # transaction the refusal rolled back, so that no window
            # passing opens it to more.
            def withdrawn_if_guessed_out!(token)
                return unless @guessed_out
                with_users { it.withdraw_invitation(token) }
            end

            private

            # Each kind guarding `invite` that its user holds, in the
            # registry's order; refused where one cannot be asked.
            def asked(invite, store)
                guarding = Proofs::ALL.map(&:new).select do |proof|
                    guarding?(proof, invite, store)
                end
                unverifiable!(guarding)
                guarding
            end

            # Whether `proof` guards `invite`, its user holding it.
            def guarding?(proof, invite, store)
                proof.guards_invitation?(invite, sesam) &&
                    proof.usable?(invite.user, store, :second)
            end

            # A kind guarding the invitation, held by its user, that no
            # list names (its verifier gone with it) refuses the link, 403
            # recovery_unavailable: the mailbox alone must not take it
            # off, and an administrator's invitation, which drops it
            # (Settings#drops?), is the way.
            def unverifiable!(guarding)
                unasked = guarding.reject { sesam.confirms.include?(it.kind) }
                return if unasked.empty?
                sesam_request.refuse(403, :recovery_unavailable,
                                     by: unasked.map(&:kind).join(" "))
            end

            def missing!(proofs)
                sesam_request.refuse(403, :confirmation_required,
                                     proofs.first.field(:second),
                                     by: proofs.map(&:kind).join(" "))
            end

            def proved!(invite, proof)
                context = ProofContext.new(sesam_request)
                held = limits.counted(counts(invite)) do
                    proof.holds?(invite.user, sesam_request.body, :second,
                                 context)
                end
                held || refused!(invite, proof)
            end

            # The invitation's wrong proofs, and the address's failures.
            def counts(invite)
                { limits.invite_second_key(invite) => guesses,
                  limits.peer_key => sesam.limits.sign_in_by_peer }
            end

            def guesses = sesam.limits.second_by_try

            # A wrong proof refused, the invitation marked for its
            # withdrawal where that was its last.
            def refused!(invite, proof)
                key = limits.invite_second_key(invite)
                @guessed_out = !sesam.throttle.retry_in(key, guesses).nil?
                sesam_request.refuse(403, proof.bound(:second).refusal)
            end
        end
    end
end
