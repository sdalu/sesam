# frozen_string_literal: true

require "stringio"

module Sesam
    module Web
        # What an event queued for the outbox carries of its request: a
        # fresh instance of the application's class whose request holds
        # the request's KEPT env keys and an empty input, so that a hook
        # run later reads where the request came from and how, and
        # nothing it bore or the route held (a credential, the cookie,
        # the body, params, the route's instance variables) outlives the
        # answer. The route's own request is left as it was.
        module Detached
            # The env keys a hook run later finds: the request's method,
            # path and query, its host, port and scheme, the address it
            # came from and what proxies said of it (Forwarded and every
            # X-Forwarded-* header Rack builds a URL from), its language
            # and user agent, and the error stream and logger Rack and
            # Sinatra write to. None carries a credential.
            KEPT = %w[REQUEST_METHOD SCRIPT_NAME PATH_INFO QUERY_STRING
                      SERVER_NAME SERVER_PORT HTTP_HOST rack.url_scheme
                      HTTPS REMOTE_ADDR HTTP_FORWARDED HTTP_X_FORWARDED_FOR
                      HTTP_X_FORWARDED_HOST HTTP_X_FORWARDED_PROTO
                      HTTP_X_FORWARDED_SSL HTTP_X_FORWARDED_SCHEME
                      HTTP_X_FORWARDED_PORT HTTP_ACCEPT_LANGUAGE
                      HTTP_USER_AGENT rack.errors rack.logger].freeze

            module_function

            # The Request of a fresh instance of `app`'s class, its env
            # the request's KEPT keys, its input empty.
            def of(app)
                env = app.request.env.slice(*KEPT)
                env["rack.input"] = StringIO.new("".b)
                Request.of(fresh(app.class, env))
            end

            # An instance of `klass` (Sinatra's new!: no middleware
            # around it) set up for `env` as Sinatra's call! sets one,
            # nothing dispatched.
            def fresh(klass, env)
                app = klass.new!
                app.instance_variable_set(:@env, env)
                app.instance_variable_set(:@params,
                                          Sinatra::IndifferentHash.new)
                app.instance_variable_set(:@request, Sinatra::Request.new(env))
                app.instance_variable_set(:@response, Sinatra::Response.new)
                app
            end

            # Work calling `target`'s `method` with the arguments: made here,
            # so that the closure holds nothing but them (a lambda made
            # in a route's method would hold the route, and its request).
            def later(target, method, *, **)
                -> { target.__send__(method, *, **) }
            end
        end
    end
end
