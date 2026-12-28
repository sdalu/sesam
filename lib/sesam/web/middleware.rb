# frozen_string_literal: true

module Sesam
    module Web
        # sesam's routes as Rack middleware, in front of an application:
        # a request asking one of them (Web.route) answered by the
        # Endpoint (Endpoint#call), never reaching the application nor
        # its filters, and any other passed to the application (#passed).
        # A front builds on it (SinatraExtension::Mounted), giving its
        # Endpoint its own way (#endpoint) and admitting the request
        # before the application (#passed).
        class Middleware
            # `app`: the Rack application behind; `endpoint`: the
            # Endpoint answering sesam's routes.
            def initialize(app, endpoint)
                @app = app
                @endpoint = endpoint
            end

            def call(env)
                route = Web.route(env["REQUEST_METHOD"], env["PATH_INFO"].to_s)
                return passed(env) unless route
                endpoint.call(env, route:)
            end

            private

            # Any other request, the application's: passed to it as it
            # came (a front's own gates it first: Mounted).
            def passed(env) = @app.call(env)

            # The Endpoint answering a route of sesam's, asked for at
            # each such request alone.
            attr_reader :endpoint
        end
    end
end
