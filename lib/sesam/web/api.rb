# frozen_string_literal: true

module Sesam
    module Web
        # What the application calls of sesam in its own routes, one
        # object a request (Request#api), each call handed to the
        # request's Web::Request, which sesam's own routes call
        # directly. A front hands it over its own way (Sinatra's: the
        # helper `sesam`, SinatraExtension); hooks and renderers find it
        # in their Context.
        class Api
            def initialize(request)
                @request = request
            end

            # The Settings the request is served with (the Endpoint's).
            def settings = @request.settings

            # The caller admitted, or 401 (Request#admit!).
            def admit! = @request.admit!

            # A write asked by a page of another origin refused, 403.
            def same_origin! = @request.same_origin!

            # Whether the route is one a caller reaches unadmitted (Web.open?).
            def open? = @request.open?

            # Who is calling: a user's name, lan:ADDR, or nil before the
            # gate.
            def who = @request.who

            # The caller whole (Access::Caller): who, and how they came
            # (how, by, issued), for an application's own rules; nil
            # before the gate.
            def caller = @request.caller

            # The browser signed in as `name` (Request#sign_in).
            def sign_in(...) = @request.sign_in(...)

            # The caller's user name by a credential of their own, a key
            # or a session, for an application's rule of who may (an
            # administrator's route). Not #who: the LAN, and a caller
            # known at an address by a user's name, have proved nothing
            # (403 user_required); a marked session is someone acting as
            # the user (403 proof_required).
            def user! = @request.user!

            # The caller by a recent proof of their own (Request#fresh!).
            def fresh!(...) = @request.fresh!(...)

            # The caller confirmed for a sensitive change
            # (Confirm#caller!).
            def confirm!(...) = @request.confirm!(...)

            # A one-shot link's token (LinkRoutes#link_issued).
            def link(...) = @request.link(...)

            # A token of the application's (LinkRoutes#token_issued).
            def token(...) = @request.token(...)

            # A token of the application's spent
            # (LinkRoutes#token_spent!).
            def spend!(...) = @request.spend!(...)

            # Data told to the change being made, for its notice
            # (Request#tell).
            def tell(**) = @request.tell(**)

            # A refusal of sesam's Messages (Request#refuse).
            def refuse(...) = @request.refuse(...)

            # The request's body, read once (Request#body).
            def body = @request.body

            # `data` answered as sesam's routes answer it (Request#answer:
            # the Endpoint's Replies).
            def answer(data) = @request.answer(data)
        end
    end
end
