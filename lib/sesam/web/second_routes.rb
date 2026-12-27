# frozen_string_literal: true

module Sesam
    module Web
        # A second proof after the first, where the application asks for
        # one (Hooks#sesam_second_by): the first answered 202 with what may
        # follow and a pending token, no session; the second completes
        # it, giving the session its pair ("password+passkey"). The
        # pending state is a token (Pending: the purpose "second", lasting ten
        # minutes and ended with the user's sessions), not a cookie: no
        # ceremony cookie is taken by it, and it is spent once.
        class SecondRoutes < Part
            ROUTES = [Route.open_to_all(:post, "/session/second/challenge",
                                        :second_challenge),
                      Route.open_to_all(:post, "/session/second",
                                        :second_given)].freeze

            # What a first proof (`identity`, its how the first kind)
            # answers: the browser signed in, or, where the application
            # asks a second proof, which may follow (202, no session
            # yet, and a pending token for the second call), each under
            # the generations the first proof read.
            def signed_in_or_second!(identity)
                name = identity.name
                kinds = second_asked(name, identity.how)
                if kinds.empty?
                    sesam_request.signed_in(identity)
                    return answer({ name: })
                end
                status(202)
                answer({ name:, second: kinds,
                         pending: part(Pending).issued(identity, kinds) })
            end

            # The options to sign the second proof with a passkey of
            # the pending user's own: their ids offered, so a key
            # that stores none answers; possession is the proof, a
            # key verifying no user among them.
            def second_challenge
                identity, kinds = part(Pending).read!
                second_kind!(kinds, Proofs::Passkey.kind)
                options = possession_of(identity.name)
                ceremony.remember(options.challenge, "second", identity.name)
                answer(options.as_json)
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
            # among what they can give (#second_usable), in its
            # order; 403 second_unavailable where it asks and none
            # can be given (an invitation is the way back).
            def second_asked(name, first)
                usable = second_usable(name, first)
                asked = Array(sesam_second_by(name, first, usable))
                        .map(&:to_s)
                return [] if asked.empty?
                kinds = asked & usable
                return kinds unless kinds.empty?
                sesam_request.refuse(403, :second_unavailable)
            end

            # The second proofs `name` can give after `first`: those
            # offered (Settings#proofs), but the first again, and a
            # passkey only where they have one.
            def second_usable(name, first)
                sesam.store do |store|
                    sesam.proofs.select do |proof|
                        proof.kind != first && proof.usable?(name, store)
                    end.map(&:kind)
                end
            end

            # The options asking possession of one of `name`'s passkeys.
            def possession_of(name)
                passkeys = part(PasskeyRoutes)
                ids = passkeys.passkey_keys { it.of(name).map(&:id) }
                passkeys.passkey!.possession(allow: ids)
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

            # The pending token and the second proof spent in one
            # transaction, and the identity read there, its how the
            # pair: of two completions, the one finding the token spent
            # by the other is 404 pending_closed and spends nothing; nil,
            # nothing spent, where the proof does not hold.
            def completed(identity, proof)
                sesam.store do |store|
                    store.transaction do
                        part(Pending).spent!(store)
                        held = second_proved(identity.name, proof, store)
                        store.rollback! unless held
                        sesam.users_in(store).identity(
                            identity.name, how: "#{identity.how}+#{held}"
                        )
                    end
                end
            end

            def second_refused!(name, proof, bound)
                proof.refused(name, :second,
                              ProofContext.new(sesam_request, nil))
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

            # The kind of `proof` where it holds, checked and spent in
            # `store`; nil for a wrong one.
            def second_proved(name, proof, store)
                context = ProofContext.new(sesam_request, store)
                proof.kind if proof.holds?(name, sesam_request.body, :second,
                                           context)
            end
        end
    end
end
