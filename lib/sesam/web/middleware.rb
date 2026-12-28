# frozen_string_literal: true

module Sesam
    module Web
        # sesam's routes as Rack middleware, in front of an application:
        # a request asking one of them (Web.route) answered by the
        # Endpoint (Endpoint#call), never reaching the application nor
        # its filters, and any other passed to the application as it
        # came. A front builds on it (SinatraExtension::Mounted), giving
        # its Endpoint its own way (#endpoint).
        class Middleware
            # `app`: the Rack application behind; `endpoint`: the
            # Endpoint answering sesam's routes.
            def initialize(app, endpoint)
                @app = app
                @endpoint = endpoint
            end

            def call(env)
                route = Web.route(env["REQUEST_METHOD"], env["PATH_INFO"].to_s)
                return @app.call(env) unless route
                endpoint.call(env, route:)
            end

            private

            # The Endpoint answering a route of sesam's, asked for at
            # each such request alone.
            attr_reader :endpoint
        end
    end
end
