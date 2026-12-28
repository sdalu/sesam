# frozen_string_literal: true

require "stringio"

module Sesam
    module Web
        # What an event queued for the outbox carries of its request: a
        # Request of the same Endpoint whose Rack request holds the
        # request's KEPT env keys and an empty input, so that a hook run
        # later reads where the request came from and how (its Context),
        # and nothing it bore or the route held (a credential, the
        # cookie, the body, params, the caller) outlives the answer. The
        # route's own request is left as it was. A hook finds there an
        # OutboxApi as `ctx.api`.
        module Detached
            # The env keys a hook run later finds: the request's method,
            # path and query, its host, port and scheme, the address it
            # came from and what proxies said of it (Forwarded and every
            # X-Forwarded-* header Rack builds a URL from), its language
            # and user agent, and the error stream and logger Rack and
            # a framework write to. None carries a credential.
            KEPT = %w[REQUEST_METHOD SCRIPT_NAME PATH_INFO QUERY_STRING
                      SERVER_NAME SERVER_PORT HTTP_HOST rack.url_scheme
                      HTTPS REMOTE_ADDR HTTP_FORWARDED HTTP_X_FORWARDED_FOR
                      HTTP_X_FORWARDED_HOST HTTP_X_FORWARDED_PROTO
                      HTTP_X_FORWARDED_SSL HTTP_X_FORWARDED_SCHEME
                      HTTP_X_FORWARDED_PORT HTTP_ACCEPT_LANGUAGE
                      HTTP_USER_AGENT rack.errors rack.logger].freeze

            module_function

            # A Request of `request`'s Endpoint, its env the request's
            # KEPT keys, each text a frozen copy (a server reusing its
            # buffers, a middleware rewriting a header after the answer
            # would change what the hook reads), its input empty, its
            # Api an OutboxApi.
            def of(request)
                env = request.env.slice(*KEPT).transform_values do |value|
                    value.is_a?(String) ? value.dup.freeze : value
                end
                env["rack.input"] = StringIO.new("".b)
                request.endpoint.request(::Rack::Request.new(env),
                                         api: OutboxApi)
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
