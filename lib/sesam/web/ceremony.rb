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
            def remember(challenge, kind, name = "")
                session = sesam.session or
                    sesam_request.refuse(404, :sign_in_off)
                purpose = "ceremony.#{kind}"
                response.set_cookie(
                    session.ceremony,
                    session.ceremony_for(issued(purpose, name, challenge),
                                         sesam.mount,
                                         Tokens.purpose(purpose).longest)
                )
            end

            # The challenge kept for `kind` and `name` (#remember),
            # spent: dropped whatever the answer, and spent in the
            # store, so that the same cookie sent again finds none.
            # Spent in `store` where the caller holds one open.
            def recalled!(kind, name = "", store = nil)
                recalled_as!([kind], name, store).last
            end

            # The ceremony kept for one of `kinds` and for `name`, spent
            # as #recalled! says: its kind and its challenge.
            def recalled_as!(kinds, name, store = nil)
                session = sesam.session
                token = session.ceremony_in(sesam_request.env)
                response.set_cookie(session.ceremony,
                                    session.forget(sesam.mount))
                in_store(store) { spent(token, kinds, name.to_s, it) } ||
                    ceremony_closed!
            end

            # The ceremony spent as #recalled_as! says, in a
            # transaction of its own: for an answer refused outside the
            # Change that would have spent it, so that it is spent
            # once, whatever the answer.
            def spent_alone!(kinds, name)
                sesam.store do |store|
                    store.transaction { recalled_as!(kinds, name, store) }
                end
            end

            def ceremony_closed!
                sesam_request.refuse(422, :ceremony_closed)
            end

            private

            # A token for `purpose` naming `name`, carrying `challenge`.
            def issued(purpose, name, challenge)
                sesam.store do |store|
                    tokens.issue(purpose, name, store:, data: challenge)
                end
            end

            # The kind among `kinds` whose token `token` is, for `name`,
            # and its challenge, the token spent; nil for none.
            def spent(token, kinds, name, store)
                kinds.each do |kind|
                    purpose = "ceremony.#{kind}"
                    found = tokens.read(purpose, token, store:)
                    next unless found&.user == name
                    return tokens.spend!(purpose, token, store:) &&
                           [kind, found.data]
                end
                nil
            end
        end
    end
end
