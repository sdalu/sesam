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
            # an env given another input reads its own. Once the
            # dispatch ended (Output#ended?: a streamed body's read), the
            # one its dispatch read, whatever a middleware made of the
            # env's rack.input since (one it handed the application
            # alone, restored).
            def body
                @read = Body.held(http) unless @read && output.ended?
                Body.raised(@read)
            end

            # What a hook and a renderer are handed first (Context).
            def context
                @context ||= Context.new(request: http, settings:, api:)
            end

            # This request read from `env` from here on, where it is
            # another env than its own: the one a front's instance is
            # dispatched, which a middleware between may have passed as
            # a copy (its rack.input another), so that the application
            # reads the request it is dispatched, as without middleware,
            # its body read from it (a copy with a body of its own).
            def reach!(env)
                return if env.equal?(http.env)
                @http = http.class.new(env)
                @context = nil
            end
        end
    end
end
