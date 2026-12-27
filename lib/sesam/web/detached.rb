# frozen_string_literal: true

require "stringio"

module Sesam
    module Web
        # What an event queued for the outbox carries of its request: a
        # copy of the application's instance whose request has the same
        # headers and env but no body (rack.input empty, the body sesam
        # parsed and Rack's form caches absent), so that a hook run
        # later reads the request and no password, credential or other
        # field of the body outlives the answer. The route's own
        # request is left as it was.
        module Detached
            # The env keys that hold the body or a request holding it.
            STRIPPED = %w[sesam.request sesam.body rack.request.form].freeze

            module_function

            # The Request of a copy of `app` without its body.
            def of(app)
                env = app.request.env.reject do |key, _|
                    STRIPPED.any? { key.start_with?(it) }
                end
                env["rack.input"] = StringIO.new("".b)
                copy = app.dup
                copy.instance_variable_set(:@env, env)
                copy.instance_variable_set(:@request, Sinatra::Request.new(env))
                copy.instance_variable_set(:@response, Sinatra::Response.new)
                Request.of(copy)
            end

            # Work calling `target`'s `method` with the arguments: made here,
            # so that the closure holds nothing but them (a lambda made
            # in a route's method would hold the route, and its request).
            def later(target, method, *)
                -> { target.__send__(method, *) }
            end
        end
    end
end
