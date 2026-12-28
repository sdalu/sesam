# frozen_string_literal: true

require "sesam/web"

module Sesam
    module Web
        # sesam's front for a bare Rack application: in a config.ru,
        # `use Sesam::Web::RackMiddleware, settings:, hooks:, replies:`
        # then `run` the application. The Endpoint is made of what it is
        # given (Endpoint.new: the whole check, BindError naming the
        # first failure) when the stack is built, so that a
        # configuration sesam cannot serve stops the boot, and no
        # RackMiddleware exists without one. A request for one of sesam's
        # routes is the Endpoint's (Middleware); every other is gated
        # (Gated) before the application, always: an application, or a
        # part of one, open to all is mounted outside it (`map`, or a
        # middleware before it in the stack). The application reaches
        # the request's Api as `env.fetch("sesam.api")` (API).
        class RackMiddleware < Middleware
            # Where the application finds the request's Api in its env.
            API = "sesam.api"

            # The Endpoint it serves with, checked and frozen.
            attr_reader :endpoint

            def initialize(app, settings:, hooks: Hooks.new,
                           replies: Replies.new)
                endpoint = Endpoint.new(settings:, hooks:, replies:)
                super(Gated.new(app, endpoint), endpoint)
            end

            # The application behind a RackMiddleware, each request
            # admitted before it: a Request of the Endpoint's made, its
            # gate run (same_origin!, then admit!), its Api handed in the
            # env (API) for the application's call alone, and what that
            # call wrote of its Output written to the application's
            # answer. A Refused raised there, by the gate or by the
            # application (api.user!), is answered as sesam's refusal
            # (Request#refusal, Output#answer). Another RackMiddleware on
            # the same env (Rack::Cascade, a nested mount) makes its own
            # Request, so admits by its own Settings, and the Api of the
            # one around it is put back once its own answered.
            class Gated
                def initialize(app, endpoint)
                    @app = app
                    @endpoint = endpoint
                end

                def call(env)
                    request = @endpoint.request(::Rack::Request.new(env))
                    around = env.fetch(API, nil)
                    begin
                        answered(env, request)
                    ensure
                        around ? env[API] = around : env.delete(API)
                    end
                end

                private

                def answered(env, request)
                    request.same_origin!
                    request.admit!
                    env[API] = request.api
                    written(*@app.call(env), request.output)
                rescue Refused => e
                    request.refusal(e)
                    request.output.answer(head: env["REQUEST_METHOD"] == "HEAD")
                end

                # The application's answer, `status`, `headers` and
                # `body`, with what `output` holds written over it in the
                # order it was written (Output#taken!): a status, headers
                # replacing their own names, a cookie its own Set-Cookie
                # line.
                def written(status, headers, body, output)
                    response = ::Rack::Response.new(body, status, headers)
                    output.taken!.each do |kind, *args|
                        case kind
                        when :status then response.status = args.first
                        when :headers then response.headers.merge!(*args)
                        when :cookie then response.set_cookie(*args)
                        else raise ArgumentError, "sesam: #{kind} is no write"
                        end
                    end
                    response.finish
                end
            end
        end
    end
end
