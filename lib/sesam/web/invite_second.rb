# frozen_string_literal: true

module Sesam
    module Web
        # What an invitation's spend takes besides its token: a proof of
        # each kind its user holds that the spend keeps
        # (Proof#guards_invitation?: an app's code where the issuer's
        # policy keeps the enrolment, a recovery link's always; at a
        # recovery link, a passkey's assertion where a second step asks
        # one), read off what is stored, each given in the same body
        # (Proof#invitation_field) and checked as a sign-in's second
        # step checks it (Proof#holds_invitation?), spent once; one whose
        # kind no list names any more refuses the link
        # (#unverifiable!). A mailbox alone (a recovery link) then sets
        # no way in that passes over a second proof the user set up.
        # Wrong ones are counted by the invitation and by address,
        # never by the user's name: whoever holds the link cannot lock
        # its owner's sign-in; past second_by_try the invitation is
        # withdrawn (#refusal_kept!), as a mailed code's token is spent
        # past its guesses.
        class InviteSecond < Part
            # The kinds `invite` asks, in their order; [] for none.
            def kinds(invite) = store { asked(invite, it) }.map(&:kind)

            # `invite` refused where a kind guarding it cannot be asked
            # (#unverifiable!): at the passkey's challenge, as at the
            # check and the spend, so that no ceremony begins for it.
            def available!(invite)
                store { asked(invite, it) }
                nil
            end

            # `invite` refused where the body lacks a proof it asks, none
            # checked (#held! checks them): before a spend's costly half.
            def given!(invite)
                store { given(invite, it) }
                nil
            end

            # `invite` held by each proof it asks, in `store` (the
            # spend's transaction, which spends the proofs with the
            # invitation): any not given, 403 confirmation_required
            # saying by what, uncounted; a wrong one refused as at a
            # second step (Proof#bound), counted by the invitation. The
            # proofs held (Proof::Proved), in order; [] where none is
            # asked.
            def held!(invite, store)
                proofs = given(invite, store)
                @given = [proofs, invite.user]
                proofs.map { proved!(invite, it) }
            end

            # What a spend not `kept` leaves (a wrong proof refused, a
            # refusal after #held!, a rollback in changed), kept
            # outside the transaction that rolled back: what each proof
            # the body gave spends alone (Proof#refused_invitation: a
            # passkey's challenge, a right one's too), so that none is
            # tried again; and the invitation `token` withdrawn where
            # its wrong proofs ran out. Once withdrawn, no window
            # passing opens it to more; before that its wrong proofs are
            # the throttle's to count, and lapse with its window.
            def refusal_kept!(token, kept:)
                given_spent_alone! unless kept
                return unless @guessed_out
                with_users { it.withdraw_invitation(token) }
            end

            private

            # The proofs `invite` asks (#asked), each in the body; 403
            # confirmation_required else.
            def given(invite, store)
                proofs = asked(invite, store)
                body = sesam_request.body
                missing = proofs.select { body[it.invitation_field].nil? }
                missing!(missing) if missing.any?
                proofs
            end

            # Each proof #held! was given, spent alone.
            def given_spent_alone!
                proofs, user = @given
                context = ProofContext.new(sesam_request)
                proofs&.each { it.refused_invitation(user, context) }
            end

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
                    proof.usable?(invite.user, store, :second, sesam)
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
                                     proofs.first.invitation_field,
                                     by: proofs.map(&:kind).join(" "))
            end

            def proved!(invite, proof)
                context = ProofContext.new(sesam_request)
                held = limits.counted(counts(invite)) do
                    proof.holds_invitation?(invite.user, sesam_request.body,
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
            # withdrawal where that was its last (#refusal_kept!).
            def refused!(invite, proof)
                key = limits.invite_second_key(invite)
                @guessed_out = !sesam.throttle.retry_in(key, guesses).nil?
                sesam_request.refuse(403, proof.bound(:second).refusal)
            end
        end
    end
end
