# frozen_string_literal: true

module Sesam
    module Web
        # sesam's routes as Rack middleware, in front of an application:
        # a request asking one of them (Web.route) answered by the
        # Endpoint (Endpoint#call: nil for one not there under its
        # settings), never reaching the application nor
        # its filters, and any other passed to the application (#passed).
        # A front builds on it (SinatraExtension::Mounted), giving its
        # Endpoint its own way (#endpoint) and admitting the request
        # before the application (#passed). It takes the request in
        # first, as its one dispatch (Dispatched#front!): a request
        # another front, or this one, took in already is AnswerError
        # before anything of it runs.
        class Middleware
            # `app`: the Rack application behind; `endpoint`: the
            # Endpoint answering sesam's routes.
            def initialize(app, endpoint)
                @app = app
                @endpoint = endpoint
            end

            def call(env)
                Dispatched.of(env).front!(dispatching)
                route = Web.route(env["REQUEST_METHOD"], env["PATH_INFO"].to_s)
                (route && endpoint.call(env, route:)) || passed(env)
            end

            private

            # Any other request, the application's: passed to it as it
            # came (a front's own gates it first: Mounted).
            def passed(env) = @app.call(env)

            # What a dispatch again names (AnswerError.again).
            def dispatching = self.class

            # The Endpoint answering a route of sesam's, asked for at
            # each such request alone.
            attr_reader :endpoint
        end
    end
end
