# frozen_string_literal: true

module Sesam
    module Web
        # What a request (Request's) reads of the Rack request it serves
        # (`http`): its env, its body, what a hook is handed, and the env
        # it reads them from, which a front moves to the one its
        # application's instance is dispatched (#reach!).
        module Reading
            def env = http.env

            # The request's body (Body.kept), read once an input and
            # kept in its env with it, or its refusal: every application
            # seeing the env reads the same bytes by the same rules, and
            # an env given another input reads its own.
            def body = Body.kept(http)

            # What a hook and a renderer are handed first (Context).
            def context
                @context ||= Context.new(request: http, settings:, api:)
            end

            # This request read from `env` from here on, where it is
            # another env than its own: the one a front's instance is
            # dispatched, which a middleware between may have passed as
            # a copy (its rack.input another), so that the application
            # reads the request it is dispatched, as without middleware,
            # its body read from it (a middleware dispatching twice, each
            # time with a body of its own).
            def reach!(env)
                return if env.equal?(http.env)
                @http = http.class.new(env)
                @context = nil
            end

            # The block run with this request read from `env` (#reach!),
            # the env read before put back once it ends: a dispatch
            # nested in another (Sinatra's call(env) from a route) reads
            # its own, and the outer one its own again past it.
            def reached(env)
                held = [@http, @context]
                reach!(env)
                yield
            ensure
                @http, @context = held
            end
        end
    end
end
