# frozen_string_literal: true

module Sesam
    module Web
        # A second proof after the first, where the application asks for
        # one (Hooks#second_by): the first answered 202 with what may
        # follow and a pending token, no session; the second completes
        # it, giving the session its pair ("password+passkey"). The
        # pending state is a token (Pending: the purpose "second", lasting ten
        # minutes and ended with the user's sessions), not a cookie: no
        # ceremony cookie is taken by it, and it is spent once. What a
        # kind asks before its second call (a passkey's challenge, a
        # code sent) is its prover's (Proof#prover), told the pending
        # kinds by #second_kind!.
        class SecondRoutes < Part
            ROUTES = [Route.open_to_all(:post, "/session/second",
                                        :second_given)].freeze

            # What a first proof (`identity`, its how the first kind)
            # answers: the browser signed in, or, where the application
            # asks a second proof, which may follow (202, no session
            # yet, and a pending token for the second call), each under
            # the generations the first proof read. `refused`: the code
            # its first proof refuses a wrong credential with (403),
            # what a user removed meanwhile is answered (Request#gone!)
            # by sesam's own reads and writes, not by the application's
            # hook (#second_asked), whose errors are its own.
            def signed_in_or_second!(identity, refused:)
                name = identity.name
                kinds = second_asked(name, identity.how, refused)
                sesam_request.acting_for!(:sign_in, refused:)
                if kinds.empty?
                    sesam_request.signed_in(identity)
                    return answer({ name: })
                end
                status(202)
                answer({ name:, second: kinds,
                         pending: part(Pending).issued(identity, kinds) })
            end

            # The second proof given: the session, its pair said, under
            # the identity its completion read (#completed).
            def second_given
                identity, kinds = part(Pending).read!
                completed = second_completed!(identity, kinds)
                sesam_request.signed_in(completed)
                answer({ name: completed.name })
            end

            # 403 confirmation_required, saying `kinds` (what the
            # pending sign-in takes), where `kind` is not among them.
            def second_kind!(kinds, kind)
                return if kinds.include?(kind)
                sesam_request.refuse(403, :confirmation_required,
                                     "pending", by: kinds.join(" "))
            end

            private

            # What the application asks after `first` for `name`,
            # among what they can give (#second_usable, `name` removed
            # meanwhile refused as `refused`), in its order; 403
            # second_unavailable where it asks and none can be given
            # (an invitation enrols no app: what the hook asks is the
            # application's to mend). The hook is told a frozen copy:
            # appending to it must not widen what is asked.
            def second_asked(name, first, refused)
                sesam_request.acting_for!(:sign_in, refused:)
                usable = second_usable(name, first)
                sesam_request.acting_for!(nil)
                asked = second_by(name, first, usable.dup.freeze)
                return [] if asked.empty?
                kinds = asked & usable
                return kinds unless kinds.empty?
                sesam_request.refuse(403, :second_unavailable)
            end

            # What second_by asks, an Array ([] for none) of kinds
            # Settings#second names: any other result is a programming
            # error (Sesam::Error, the request failing as any hook
            # raising does), never a sign-in with no second step, which
            # nil would read as, nor one whose stray kind is passed over.
            def second_by(name, first, usable)
                asked = hook(:second_by, name, first, usable)
                unless asked.is_a?(Array)
                    raise Sesam::Error, "second_by returned a " \
                                        "#{asked.class}, not an Array"
                end
                named!(asked, sesam.second, "second_by",
                       "Settings#second")
            end

            # The second proofs `name` can give after `first`: those
            # asked second (Settings#second), but the first again, and a
            # passkey only where they have one.
            def second_usable(name, first)
                store do |store|
                    (sesam.second - [first]).select do |kind|
                        Proofs[kind].usable?(name, store, :second, sesam)
                    end
                end
            end

            # The identity the second proof the body gives completes,
            # among `kinds`, its failures then forgotten; 403 as its
            # Proof#bound says where it does not hold, counted, what it
            # spends alone spent (Proof#refused).
            def second_completed!(identity, kinds)
                name = identity.name
                proof, bound = second_given_of(kinds)
                second_kind!(kinds, proof&.kind)
                completed = limits.bounded(name, bound) do
                    completed(identity, proof)
                end
                second_refused!(name, proof, bound) unless completed
                limits.bound_forgotten!(name, bound)
                completed
            end

            # The second proof and the pending token spent in one
            # transaction (#second_held), and the identity read there,
            # its how the pair; nil where the proof does not hold. The
            # user's row is locked before the proof writes theirs, as
            # wherever both are written; one gone closes the sign-in
            # (Gone).
            def completed(identity, proof)
                store do |store|
                    store.transaction do
                        users = sesam.users_in(store)
                        users.held!(identity.name)
                        held = second_held(identity.name, proof, store)
                        held && users.identity(
                            identity.name, how: "#{identity.how}+#{held}"
                        )
                    end
                end
            end

            # The kind of `proof` where it holds, spent, then the pending
            # token; nil where it does not, the token left open. Of two
            # completions, the one finding the token spent by the other
            # is 404 pending_closed, a proof refused as spent by the
            # other among them (a code, a passkey's ceremony), no
            # failure counted. Nothing is rolled back for a wrong proof:
            # a transaction the application opened around the request
            # would leave with it, unanswered.
            # The token's spend comes last, so that the 404 alone follows
            # a proof spent: undone with sesam's own transaction, kept in
            # the application's.
            def second_held(name, proof, store)
                pending = part(Pending)
                held = still_pending(pending, store) do
                    second_proved(name, proof)
                end
                held ? pending.spent!(store) : pending.open!(store)
                held
            end

            # The block, a proof's check: a refusal it raises stands only
            # where the pending token is open still, 404 pending_closed
            # else, carrying what the first owned (a ceremony's cookie
            # dropped). The token is read after the check, not before:
            # where transactions overlap, the check waits for the other
            # completion, and a read before it would find the token open.
            def still_pending(pending, store)
                yield
            rescue Refused => e
                begin
                    pending.open!(store)
                rescue Refused => closed
                    closed.owning!(e.owned)
                    raise
                end
                raise
            end

            def second_refused!(name, proof, bound)
                proof.refused(name, :second,
                              ProofContext.new(sesam_request))
                sesam_request.refuse(403, bound.refusal)
            end

            # The first of `kinds` the body gives (its field,
            # Proof#field), nil for none; and how its tries are bounded
            # (Proof#bound), all second proofs' alike where none is given.
            def second_given_of(kinds)
                proofs = kinds.map { Proofs[it] }
                body = sesam_request.body
                proof = proofs.find { !body[it.field(:second)].nil? }
                [proof, (proof || proofs.first).bound(:second)]
            end

            # The kind of `proof` where it holds, checked and spent in the
            # request's store; nil for a wrong one.
            def second_proved(name, proof)
                context = ProofContext.new(sesam_request)
                proof.kind if proof.holds?(name, sesam_request.body, :second,
                                           context)
            end
        end
    end
end
