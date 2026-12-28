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

    private

    def mounting = app { use Sub }
end
