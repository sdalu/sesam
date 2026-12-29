# frozen_string_literal: true

require "json"
require "rack/builder"
require "rack/lint"
require "rack/mock_request"

require "test_helper"
require "suite_policies"
require "sesam/web/rack_middleware"

# What the tests of sesam's Rack front (Web::RackMiddleware) share: a
# store holding alice with her password, Settings trusting the LAN
# (192.0.2.0/24), and an application behind sesam as small as a
# config.ru's `run` takes, which records each Api it reached
# (@reached).
module RackSupport
    HOST     = "app.example.org"
    LAN      = "192.0.2.10"
    WAN      = "203.0.113.7"
    PASSWORD = "a long enough password"

    def setup
        @store = TestStore.fresh
        Sesam::Users.new(@store).add("alice")
        Sesam::Users.new(@store).password!("alice", PASSWORD)
        @reached = []
    end

    def settings(**given)
        given = { app: "app", lan: ["127.0.0.0/8", "192.0.2.0/24"],
                  proxies: [], fresh_for: 600, sign_in: %w[password],
                  session: Sesam::Session.new("s" * 40, lifetime: 3600),
                  **given }
        Sesam::Settings.new(store: ->(&block) { block.call(@store) },
                            **SuitePolicies.laid(given))
    end

    # The application behind sesam (#routed), recording the Api it
    # reached in its env.
    def downstream
        lambda do |env|
            api = env.fetch(Sesam::Web::RackMiddleware::API)
            @reached << api
            [200, {}, [routed(api, env["REQUEST_METHOD"], env["PATH_INFO"])]]
        end
    end

    # GET /secret for a user (api.user!), POST /as/NAME signing its
    # caller in as NAME, and any other path answered an empty answer.
    def routed(api, verb, path)
        case [verb, path]
        in ["GET" | "HEAD", "/secret"] then api.answer({ user: api.user! })
        in ["POST", %r{\A/as/(\w+)\z}]
            api.sign_in(Regexp.last_match(1), how: "as", by: api.who)
            api.answer({})
        else api.answer({})
        end
    end

    # `app` behind a RackMiddleware given `given`, as a config.ru's
    # Rack::Builder builds it.
    def built(given, app)
        middleware = Sesam::Web::RackMiddleware
        Rack::Builder.new do
            use middleware, settings: given
            run app
        end.to_app
    end

    # The application called (@app, else the downstream behind a
    # RackMiddleware given #settings).
    def app = @app ||= built(settings, downstream)

    # Its answer to `verb` `path` over https from `peer`, through
    # Rack::Lint.
    def call(verb, path, body = nil, peer: WAN, **headers)
        Rack::MockRequest.new(Rack::Lint.new(app)).request(
            verb, "https://#{HOST}#{path}",
            input: body && JSON.generate(body),
            "CONTENT_TYPE" => "application/json", "REMOTE_ADDR" => peer,
            **headers
        )
    end

    # alice's session cookie, as signing in by password gives it.
    def signed_in
        got = call("POST", "/session/password",
                   { name: "alice", password: PASSWORD })
        assert_equal 200, got.status, "alice's sign-in refused"
        got.headers["set-cookie"][/\A__Host-sesam_session=[^;]*/]
    end

    # A refusal's status and code.
    def said(got) = [got.status, JSON.parse(got.body)["code"]]
end
