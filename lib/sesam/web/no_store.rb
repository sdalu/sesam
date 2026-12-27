# frozen_string_literal: true

require "mustermann"

module Sesam
    module Web
        # What every answer of a sesam route says (Web.registered uses
        # it): `Cache-Control: no-store`, so that no cache on the way,
        # nor the browser's, keeps what a sign-in, a session or a
        # refusal answers. Rack middleware around the application, so
        # that it is set on the final answer: a refusal the
        # application's own filters raise before the route runs, an
        # answer a declared renderer (sesam_replies) gave its own
        # policy, an application's after filter. A route of the
        # application's own keeps the application's policy.
        class NoStore
            HEADER = "cache-control"

            # `settings`: the application's (its class), read at each
            # request for strict_paths.
            def initialize(app, settings)
                @app = app
                @settings = settings
            end

            def call(env)
                status, headers, body = @app.call(env)
                strict = @settings.strict_paths?
                stored!(headers) if NoStore.sesam?(env, strict:)
                [status, headers, body]
            end

            # Whether the request is for one of sesam's routes (Web::SETS),
            # a HEAD as its GET, as the application routes it: where its
            # paths are not `strict`, Sinatra's strict_paths false, a
            # trailing slash dropped as Sinatra drops it.
            def self.sesam?(env, strict: true)
                verb = env["REQUEST_METHOD"]
                verb = "GET" if verb == "HEAD"
                path = routed(env["PATH_INFO"].to_s, strict)
                patterns.any? { |on, route| on == verb && route.match(path) }
            end

            # `path` as Sinatra matches it against a route.
            def self.routed(path, strict)
                return path if strict || path == "/" || !path.end_with?("/")
                path.chomp("/")
            end

            # Each of sesam's routes as its verb and path pattern.
            def self.patterns
                @patterns ||= SETS.flat_map do |set|
                    set::ROUTES.map do |route|
                        [route.verb.to_s.upcase, Mustermann.new(route.path)]
                    end
                end.freeze
            end

            private

            # `headers` saying no-store alone, whatever case another
            # spelling of the header was set in.
            def stored!(headers)
                headers.each_key.select { HEADER.casecmp?(it) }
                       .each { headers.delete(it) }
                headers[HEADER] = "no-store"
            end
        end
    end
end
