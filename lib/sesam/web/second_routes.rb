# frozen_string_literal: true

module Sesam
    module Web
        # A second proof after the first, where the application asks for
        # one (Hooks#sesam_second_by): the first answered 202 with what may
        # follow and a pending token, no session; the second completes
        # it, giving the session its pair ("password+passkey"). The
        # pending state is a token (the purpose "second", lasting ten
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
                         pending: pending_for(identity, kinds) })
            end

            # The options to sign the second proof with a passkey of
            # the pending user's own: their ids offered, so a key
            # that stores none answers; possession is the proof, a
            # key verifying no user among them.
            def second_challenge
                identity, kinds = pending!
                name = identity.name
                second_kind!(kinds, Proofs::Passkey.kind)
                passkeys = part(PasskeyRoutes)
                ids = passkeys.passkey_keys { it.of(name).map(&:id) }
                options = passkeys.passkey!.possession(allow: ids)
                ceremony.remember(options.challenge, "second", name)
                answer(options.as_json)
            end

            # The second proof given: the session, its pair said, under
            # the generations the pending token was read with.
            def second_given
                identity, kinds = pending!
                name = identity.name
                kind = second_kind_proved!(name, kinds)
                pending_closed! unless pending_spent
                sesam_request.signed_in(identity.as("#{identity.how}+#{kind}"))
                answer({ name: })
            end

            # The pending sign-in the body names: its user's identity
            # (how: the first proof), read with the token, and the
            # second kinds; 404 pending_closed for one forged, lapsed,
            # spent, or outlived by the user's sessions ended.
            def pending!
                found, identity = sesam.store do |store|
                    store.transaction { pending_read(store) }
                end
                pending_closed! unless found
                first, kinds = found.data.split(":", 2)
                [identity.as(first), kinds.split]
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

            # The pending token and the identity of its user, read
            # together; nil where it is not open.
            def pending_read(store)
                found = tokens&.read("second", pending_token, store:)
                identity = found && sesam.users_in(store).identity(
                    found.user, how: "second"
                )
                [found, identity] if identity
            end

            # The pending token, under the generations the first proof
            # read.
            def pending_for(identity, kinds)
                data = "#{identity.how}:#{kinds.join(" ")}"
                sesam.store do |store|
                    tokens.issue("second", identity.name, store:, data:,
                                                          gens: identity.gens)
                end
            end

            # The body's pending token spent; nil where it was meanwhile.
            def pending_spent
                sesam.store do |store|
                    tokens.spend!("second", pending_token, store:)
                end
            end

            def pending_token = sesam_request.body["pending"].to_s

            def pending_closed!
                sesam_request.refuse(404, :pending_closed, "pending")
            end

            # The kind of the second proof the body gives, among `kinds`,
            # where it holds, its failures then forgotten; 403 as its
            # Proof#bound says where it does not, counted.
            def second_kind_proved!(name, kinds)
                proof, bound = second_given_of(kinds)
                kind = limits.bounded(name, bound) do
                    second_proved(name, kinds, proof)
                end
                sesam_request.refuse(403, bound.refusal) unless kind
                limits.bound_forgotten!(name, bound)
                kind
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

            # The kind of `proof`, the first of `kinds` the body gives (its
            # field, Proof#field), where it holds; nil for a wrong one,
            # counted. None given is said, not counted.
            def second_proved(name, kinds, proof)
                second_kind!(kinds, proof&.kind)
                context = ProofContext.new(sesam_request, nil)
                proof.kind if proof.holds?(name, sesam_request.body, :second,
                                           context)
            end
        end
    end
end
