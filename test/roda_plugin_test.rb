# frozen_string_literal: true

require "roda_support"

# sesam's front for Roda (RodaPlugin): sesam's routes answered before
# the routing tree, every other request admitted first, the request's
# Api as r.sesam, and a Refused raised in the tree answered as sesam's
# refusal whichever side of it error_handler was loaded.
class RodaPluginTest < Minitest::Test
    include RodaSupport

    def test_sesam_s_routes_are_answered_before_the_tree
        got = call(app, "GET", "/session", peer: LAN)
        assert_equal [200, "lan:#{LAN}"], [got.status, data(got)["name"]]
        assert_equal "no-store", got.headers["cache-control"]
        assert_empty @ran, "the tree ran for one of sesam's routes"
    end

    def test_a_route_of_the_tree_is_refused_unsigned
        assert_equal [401, "sign_in_required"],
                     said(call(app, "GET", "/secret"))
        assert_empty @ran, "the tree ran for a caller refused"
    end

    def test_a_route_of_the_tree_is_served_signed_in
        got = call(app, "GET", "/secret", "HTTP_COOKIE" => signed_in(app))
        assert_equal [200, "alice"], [got.status, data(got)["user"]]
        assert_equal "application/json", got.headers["content-type"]
    end

    # What the tree's Api writes (a session's cookie, a status) is
    # answered, a halt of the tree's (a redirect) included.
    def test_what_the_tree_writes_is_answered_through_a_halt
        got = call(app, "POST", "/as", peer: LAN)
        assert_equal [302, "/"], [got.status, got.headers["location"]]
        assert_match(/\A__Host-sesam_session=[^;]+;/, got.headers["set-cookie"])
    end

    def test_a_refusal_in_the_tree_is_sesam_s_after_error_handler
        handled = app { plugin(:error_handler) { "handled #{it.class}" } }
        assert_refused_and_handled(handled)
    end

    # An application's own _handle_error, around error_handler's,
    # decorating its answer, is still called under sesam.
    def test_an_application_s_handle_error_still_answers
        klass = app do
            plugin(:error_handler) { "handled #{it.class}" }
            define_method(:_handle_error) do |error|
                super(error).tap { it[1]["x-decorated"] = "1" }
            end
            private :_handle_error
        end
        got = call(klass, "GET", "/broken", peer: LAN)
        assert_equal [500, "handled IOError", "1"],
                     [got.status, got.body, got.headers["x-decorated"]]
    end

    def test_a_refusal_in_the_tree_is_sesam_s_before_error_handler
        handled = Class.new(Roda) do
            plugin(:error_handler) { "handled #{it.class}" }
        end
        configured(handled)
        assert_refused_and_handled(handled)
    end

    def test_r_sesam_is_the_request_s_api
        got = call(app, "GET", "/api", peer: LAN)
        assert_equal [200, "Sesam::Web::Api lan:#{LAN} true"],
                     [got.status, got.body]
    end

    def test_a_head_is_answered_as_its_get_with_no_body
        get = call(app, "GET", "/session", peer: LAN)
        head = call(app, "HEAD", "/session", peer: LAN)
        assert_equal [200, ""], [head.status, head.body]
        assert_equal get.headers.to_h, head.headers.to_h
    end

    # A before hook is the application's: it runs once the caller is
    # admitted, even loaded after sesam's plugin.
    def test_a_before_hook_runs_once_admitted
        ran = @ran
        hooked = app do
            plugin :hooks
            before { ran << :before }
        end
        call(hooked, "GET", "/secret")
        call(hooked, "GET", "/session", peer: LAN)
        assert_empty @ran, "a before hook ran for a caller not admitted"
        call(hooked, "GET", "/api", peer: LAN)
        assert_equal %i[before tree], @ran
    end

    # A Set-Cookie the tree set as an Array (frozen, or shared with
    # another answer) is copied before sesam adds its cookie to it.
    def test_a_cookie_array_of_the_tree_s_is_not_changed
        got = call(cookied(["theme=dark"].freeze), "POST", "/as", peer: LAN)
        assert_equal 302, got.status
        assert_match(/\Atheme=dark\n__Host-sesam_session=/,
                     Array(got.headers["set-cookie"]).join("\n"))
    end

    private

    # The application whose every route sets `cookies` as its
    # Set-Cookie, then signs its caller in as alice (POST /as).
    def cookied(cookies)
        klass = Class.new(Roda)
        klass.plugin Sesam::Web::RodaPlugin, settings: settings
        klass.route do |r|
            response.headers["set-cookie"] = cookies
            RodaSupport.as(r)
        end
        klass
    end

    # Its refusal sesam's, at its status, the error handler never run
    # over it; any other exception the error handler's.
    def assert_refused_and_handled(handled)
        assert_equal [403, "user_required"],
                     said(call(handled, "GET", "/secret", peer: LAN))
        got = call(handled, "GET", "/broken", peer: LAN)
        assert_equal [500, "handled IOError"], [got.status, got.body]
    end
end
