# frozen_string_literal: true

module Sesam
    module Web
        # A passkey ceremony between its two calls (PasskeyRoutes,
        # InviteRoutes): the challenge kept in a signed cookie
        # (Session#challenge_cookie), with what it is for and whom, and
        # spent once at the answer.
        class Ceremony < Part
            # The authenticator's answer, from the body.
            def credential
                credential = sesam_request.body["credential"]
                return credential if credential.is_a?(Hash)
                sesam_request.refuse(422, :credential_missing, "credential")
            end

            # The challenge kept for the ceremony's second call, with
            # what it is for (`purpose`: sign_in, register, invited)
            # and whom (`name`, none to sign in), so that no other
            # ceremony's answer, nor another caller's, is taken for it.
            def remember(challenge, purpose, name = "")
                session = sesam.session or
                    sesam_request.refuse(404, :sign_in_off)
                kept = "#{purpose}:#{name}:#{challenge}"
                response.set_cookie(
                    session.ceremony,
                    session.challenge_cookie(kept, sesam.mount)
                )
            end

            # The challenge kept for `purpose` and `name` (#remember),
            # spent: dropped whatever the answer, and remembered as
            # spent, so that the same cookie sent again finds none. A
            # name has no colon (Users::NAME), nor a purpose. Spent in
            # `store` where the caller holds one open.
            def recalled!(purpose, name = "", store = nil)
                recalled_as!([purpose], name, store).last
            end

            # The ceremony kept for one of `purposes` and for `name`, spent as
            # #recalled! says: its purpose and its challenge.
            def recalled_as!(purposes, name, store = nil)
                session = sesam.session
                kept = session.challenge_from(sesam_request.env)
                response.set_cookie(session.ceremony,
                                    session.forget(sesam.mount))
                kind, challenge = kept_for(kept, purposes, name)
                ceremony_expired! unless challenge &&
                                         spent_now?(challenge, store)
                [kind, challenge]
            end

            def ceremony_expired!
                sesam_request.refuse(422, :ceremony_expired)
            end

            private

            def spent_now?(challenge, store)
                spend_once!("ceremony:#{challenge}", Session::CEREMONY, store)
            end

            # The purpose and challenge `kept` holds, where it was kept
            # for one of `purposes` and for `name`; nil else.
            def kept_for(kept, purposes, name)
                kind, whose, challenge = kept.to_s.split(":", 3)
                return unless purposes.include?(kind) && whose == name.to_s
                [kind, challenge]
            end
        end
    end
end
