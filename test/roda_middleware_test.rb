# frozen_string_literal: true

require "roda_support"

# Middleware a configured class mounts with `use` runs behind sesam's
# gate: Roda builds it outside the instance dispatch Gated wraps, so
# the class's rack app is wrapped (RodaPlugin::Admitted), every
# request admitted before the middleware runs, sesam's own routes
# answered first.
class RodaMiddlewareTest < Minitest::Test
    include RodaSupport

    # A middleware answering /sub itself, before the tree.
    class Sub
        def initialize(app) = @app = app

        def call(env)
            return @app.call(env) unless env["PATH_INFO"] == "/sub"
            [200, { "content-type" => "text/plain" }, ["sub"]]
        end
    end

    def test_a_use_d_sub_app_is_refused_unsigned
        assert_equal [401, "sign_in_required"],
                     said(call(mounting, "GET", "/sub"))
    end

    # The class frozen, as config.ru runs it.
    def test_a_use_d_sub_app_serves_one_signed_in
        klass = mounting.freeze
        got = call(klass, "GET", "/sub", "HTTP_COOKIE" => signed_in(klass))
        assert_equal [200, "sub"], [got.status, got.body]
    end

    def test_a_cross_site_write_to_a_use_d_sub_app_is_refused
        klass = mounting
        got = call(klass, "POST", "/sub", {},
                   "HTTP_COOKIE" => signed_in(klass),
                   "HTTP_SEC_FETCH_SITE" => "cross-site")
        assert_equal [403, "cross_origin"], said(got)
    end

    # The tree behind the middleware is served as without it: sesam's
    # route, the gate's refusal, and a route signed in, its r.sesam the
    # request's one Api.
    def test_the_tree_behind_the_middleware_is_served_as_without
        klass = mounting
        assert_equal 200, call(klass, "GET", "/session", peer: LAN).status
        assert_equal [401, "sign_in_required"],
                     said(call(klass, "GET", "/secret"))
        got = call(klass, "GET", "/api", "HTTP_COOKIE" => signed_in(klass))
        assert_equal "Sesam::Web::Api alice true", got.body
    end

    # A middleware answering `path` itself.
    class Grab
        def initialize(app, path)
            @app = app
            @path = path
        end

        def call(env)
            return @app.call(env) unless env["PATH_INFO"] == @path
            [200, { "content-type" => "text/plain" }, ["grabbed"]]
        end
    end

    # sesam's own routes are answered before any middleware the class
    # mounts: one that would answer /session itself never sees it.
    def test_sesam_s_routes_are_answered_before_the_middleware
        got = call(app { use Grab, "/session" }, "GET", "/session", peer: LAN)
        assert_equal 200, got.status
        refute_equal "grabbed", got.body
        assert_equal "lan", JSON.parse(got.body).dig("data", "via")
    end

    # A path sesam's under a setting alone (own_keys) is, without it, as
    # any other of the application's: the middleware's, once admitted.
    def test_a_path_not_sesam_s_here_reaches_the_middleware
        klass = app { use Grab, "/keys" }
        assert_equal [401, "sign_in_required"],
                     said(call(klass, "GET", "/keys"))
        got = call(klass, "GET", "/keys", "HTTP_COOKIE" => signed_in(klass))
        assert_equal "grabbed", got.body
    end

    # A middleware passing on a copy of the env with another body.
    class Swap
        def initialize(app) = @app = app

        def call(env)
            input = StringIO.new(JSON.generate({ swapped: true }))
            @app.call(env.merge("rack.input" => input))
        end
    end

    # r.sesam reads the request the tree is dispatched, the env a
    # middleware passed on, its caller the one admitted before it.
    def test_r_sesam_reads_the_env_the_middleware_passed_on
        klass = app { use Swap }
        klass.route do |r|
            r.post("echo") { [r.sesam.who, r.sesam.body].to_json }
        end
        got = call(klass, "POST", "/echo", { swapped: false }, peer: LAN)
        assert_equal [200, ["lan:#{LAN}", { "swapped" => true }]],
                     [got.status, JSON.parse(got.body)]
    end

    # The class's rack app is published gated or not at all: no
    # caller asking it while it is first built (a class not frozen)
    # is handed the middleware alone.
    def test_the_rack_app_is_published_gated_only
        klass = mounting
        seen = []
        trace = TracePoint.new(:return) do |point|
            next unless point.method_id == :build_rack_app
            seen << point.self.instance_variable_get(:@app)
        end
        trace.enable { klass.app }
        refute_empty seen
        seen.each { assert_kind_of(Sesam::Web::RodaPlugin::Admitted, it) }
    end

    private

    def mounting = app { use Sub }
end
