# frozen_string_literal: true

require "sesam/web/rack_middleware"

# An application behind sesam with no framework, a Rack application
# alone: sesam's sign-in routes in front of it (POST /session/password,
# DELETE /session, GET /session), every other request admitted by
# sesam before it is called (Sesam::Web::RackMiddleware), and one route
# of its own for a user alone. It reaches the request's Api in its env
# (RackMiddleware::API, "sesam.api").
class RackExampleApp
    def call(env)
        api = env.fetch(Sesam::Web::RackMiddleware::API)
        case [env["REQUEST_METHOD"], env["PATH_INFO"]]
        in ["GET" | "HEAD", "/secret"]
            # A user by a credential of their own: a session here.
            [200, {}, [api.answer({ user: api.user! })]]
        else [404, { "content-type" => "text/plain" }, ["not found\n"]]
        end
    end
end
