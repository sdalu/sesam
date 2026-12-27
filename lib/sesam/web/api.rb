# frozen_string_literal: true

module Sesam
    module Web
        # What the application calls of sesam, each handed to the
        # request's Web::Request, which sesam's own routes call directly.
        # Registering sesam over an application that defines one of these
        # already raises (Web.registered): one of them would mean two
        # things in its routes.
        module Api
            # The caller admitted, or 401 (Request#admit!).
            def sesam_admit! = sesam_request.admit!

            # A write asked by a page of another origin refused, 403.
            def sesam_same_origin! = sesam_request.same_origin!

            # Whether the route is one a caller reaches unadmitted (Web.open?).
            def sesam_open? = sesam_request.open?

            # Who is calling: a user's name, lan:ADDR, or nil before the
            # gate.
            def sesam_who = sesam_request.who

            # The caller whole (Access::Caller): who, and how they came
            # (how, by, issued), for an application's own rules; nil
            # before the gate.
            def sesam_caller = sesam_request.caller

            # The browser signed in as `name` (Request#sign_in).
            def sesam_sign_in(...) = sesam_request.sign_in(...)

            # The caller's user name by a credential of their own, a key
            # or a session, for an application's rule of who may (an
            # administrator's route). Not #who: the LAN, and a caller
            # known at an address by a user's name, have proved nothing
            # (403 user_required); a marked session is someone acting as
            # the user (403 proof_required).
            def sesam_user! = sesam_request.user!

            # The caller by a recent proof of their own (Request#fresh!).
            def sesam_fresh!(...) = sesam_request.fresh!(...)

            # The caller confirmed for a sensitive change
            # (Confirm#caller!).
            def sesam_confirm!(...) = sesam_request.confirm!(...)

            # A one-shot link's token (LinkRoutes#link_issued).
            def sesam_link(...) = sesam_request.link(...)

            # A token of the application's (LinkRoutes#token_issued).
            def sesam_token(...) = sesam_request.token(...)

            # A token of the application's spent
            # (LinkRoutes#token_spent!).
            def sesam_spend!(...) = sesam_request.spend!(...)

            # Data told to the change being made, for its notice
            # (Request#tell).
            def sesam_tell(**) = sesam_request.tell(**)

            # A refusal of sesam's Messages (Request#refuse).
            def sesam_refuse(...) = sesam_request.refuse(...)

            # The request's body, read once (Request#body).
            def sesam_body = sesam_request.body

            # `data` answered as sesam's routes answer it (Request#answer:
            # the application's declared `sesam_replies`, else Replies).
            def sesam_answer(data) = sesam_request.answer(data)

            private

            def sesam_request = Request.of(self)
        end
    end
end
