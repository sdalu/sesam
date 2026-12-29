# frozen_string_literal: true

module Sesam
    module Web
        # A passkey ceremony between its two calls (PasskeyRoutes,
        # InviteRoutes): the challenge carried in a cookie holding a
        # token of the ceremony's kind (ceremony.KIND, Settings#tokens),
        # naming whom it is for, and spent once in the store at the
        # answer. A key per kind: no session, nor another kind's
        # ceremony, passes for one, whatever a user is named.
        class Ceremony < Part
            # The authenticator's answer, from the body.
            def credential
                credential = sesam_request.body["credential"]
                return credential if credential.is_a?(Hash)
                sesam_request.refuse(422, :credential_missing, "credential")
            end

            # The challenge kept for the ceremony's second call, with
            # what it is for (`kind`: sign_in, register, invited...)
            # and whom (`name`, none to sign in), so that no other
            # ceremony's answer, nor another caller's, is taken for it.
            # `gens`: the generations it is bound to, a confirmation's
            # (Confirm#confirmed_gens), else `name`'s as they are now;
            # `proved`, that confirmation, carried before the challenge
            # where given (CarriedProof).
            def remember(challenge, kind, name = "", gens: nil, proved: nil)
                session = sesam.session or
                    sesam_request.refuse(404, :sign_in_off)
                purpose = "ceremony.#{kind}"
                data = proved ? CarriedProof.wrap(proved, challenge) : challenge
                cookie(
                    session.ceremony,
                    session.ceremony_for(issued(purpose, name, data, gens),
                                         sesam.cookie_path,
                                         Tokens.purpose(purpose).longest)
                )
            end

            # The challenge kept for `kind` and `name` (#remember),
            # spent: dropped whatever the answer, and spent in the
            # store, so that the same cookie sent again finds none.
            # Spent in the request's store (Request#store).
            def recalled!(kind, name = "")
                recalled_as!([kind], name).last
            end

            # The ceremony kept for one of `kinds` and for `name`, spent
            # as #recalled! says: its kind and its challenge.
            def recalled_as!(kinds, name)
                token = dropped
                store { spent(token, kinds, name.to_s, it) } ||
                    ceremony_closed!
            end

            # The ceremony kept for `kind` and `name`, read and not spent
            # (#spent_now! spends it): its token and its challenge; 422
            # ceremony_closed for none. Its cookie dropped whatever the
            # answer.
            def recalled(kind, name)
                token = dropped
                purpose = "ceremony.#{kind}"
                found = store { tokens.read(purpose, token, store: it, held:) }
                ceremony_closed! unless found&.user == name.to_s
                [token, found.data]
            end

            # The ceremony #recalled read, spent; false where it was
            # meanwhile.
            def spent_now!(kind, token)
                purpose = "ceremony.#{kind}"
                store do |opened|
                    !tokens.spend!(purpose, token, store: opened, held:).nil?
                end
            end

            # The ceremony spent as #recalled_as! says, in a transaction
            # of its own, or the caller's where one is open (kept or
            # undone with it): for an answer refused outside the Change
            # that would have spent it, so that it is spent once,
            # whatever the answer.
            def spent_alone!(kinds, name)
                store do |store|
                    store.transaction { recalled_as!(kinds, name) }
                end
            end

            # The same where one is still open, nil where none is: a
            # refusal's cleanup, which raises no refusal of its own, so
            # that the cookie it drops is the refusal's answered
            # (Request#owning), not one swallowed.
            def spent_alone(kinds, name)
                token = dropped
                store do |store|
                    store.transaction { spent(token, kinds, name.to_s, store) }
                end
            end

            def ceremony_closed!
                sesam_request.refuse(422, :ceremony_closed)
            end

            private

            # The ceremony's token the request carries, its cookie dropped,
            # on the ceremony's refusal too (Output#kept_cookie), once a
            # request: a refusal's cleanup recalling it again (#spent_alone)
            # drops no second line.
            def dropped
                session = sesam.session
                unless @dropped
                    kept_cookie(session.ceremony,
                                session.forget(sesam.cookie_path))
                    @dropped = true
                end
                session.ceremony_in(sesam_request.env)
            end

            # A token for `purpose` naming `name`, carrying `challenge`,
            # bound to `gens` where given, to theirs else (#token_for);
            # one naming nobody (a sign-in's) bound to none.
            def issued(purpose, name, challenge, gens)
                return token_for(purpose, name, data: challenge, gens:) unless
                    name.empty?
                store do |store|
                    tokens.issue(purpose, name, store:, data: challenge)
                end
            end

            # The kind among `kinds` whose token `token` is, for `name`,
            # and its challenge, the token spent; nil for none.
            def spent(token, kinds, name, store)
                kinds.each do |kind|
                    purpose = "ceremony.#{kind}"
                    found = tokens.read(purpose, token, store:, held:)
                    next unless found&.user == name
                    return tokens.spend!(purpose, token, store:, held:) &&
                           [kind, found.data]
                end
                nil
            end
        end
    end
end
