# frozen_string_literal: true

require "rack_support"

# sesam's Rack front (Web::RackMiddleware), in a Rack::Builder as a
# config.ru writes it: sesam's routes answered by its Endpoint; every
# other request admitted (same_origin! then admit!) before the
# application behind it, which reaches the request's Api in its env
# (API) and writes its answer through it; a Refused raised there
# rendered as sesam's refusal; a HEAD answered with no body.
class RackMiddlewareTest < Minitest::Test
    include RackSupport

    def test_a_route_of_sesam_s_is_its_endpoint_s
        got = call("GET", "/session", peer: LAN)
        assert_equal [200, "lan:#{LAN}", "no-store"],
                     [got.status, JSON.parse(got.body).dig("data", "name"),
                      got.headers["cache-control"]]
        assert_empty @reached, "a route of sesam's reached the application"
    end

    def test_the_application_s_route_is_refused_unsigned
        assert_equal [401, "sign_in_required"], said(call("GET", "/secret"))
        assert_empty @reached, "an unadmitted caller reached the application"
    end

    def test_the_application_s_route_is_served_signed_in
        got = call("GET", "/secret", "HTTP_COOKIE" => signed_in)
        assert_equal [200, "alice", "application/json"],
                     [got.status, JSON.parse(got.body).dig("data", "user"),
                      got.headers["content-type"]]
    end

    def test_a_cross_site_write_is_refused_before_the_application
        got = call("POST", "/as/alice", {},
                   peer: LAN, "HTTP_SEC_FETCH_SITE" => "cross-site")
        assert_equal [403, "cross_origin"], said(got)
        assert_empty @reached, "a cross-site write reached the application"
    end

    # The LAN is admitted, but is no user: api.user! raises a Refused
    # in the application's route, rendered as sesam renders it.
    def test_a_refused_of_the_application_s_is_sesam_s_refusal
        got = call("GET", "/secret", peer: LAN)
        assert_equal [403, "user_required", "no-store"],
                     [*said(got), got.headers["cache-control"]]
    end

    def test_the_application_reaches_the_request_s_api_in_its_env
        call("GET", "/who", peer: LAN)
        api, = @reached
        assert_kind_of Sesam::Web::Api, api
        assert_equal "lan:#{LAN}", api.who
    end

    # A cookie the application's route writes through its Api (a
    # session given) reaches its answer.
    def test_what_the_api_writes_reaches_the_application_s_answer
        got = call("POST", "/as/alice", {}, peer: LAN)
        assert_equal 200, got.status
        assert_match(/\A__Host-sesam_session=/, got.headers["set-cookie"])
    end

    # The application's answer holding a Set-Cookie list it keeps (one
    # it reuses, one frozen): sesam's cookie goes into a copy, so that
    # the next caller is not handed it.
    def test_a_cookie_leaves_the_application_s_list_as_it_was
        [%w[app=1], %w[app=1].freeze].each do |kept|
            @app = built(settings, lambda do |env|
                env.fetch(Sesam::Web::RackMiddleware::API)
                   .sign_in("alice", how: "as", by: "test")
                [200, { "set-cookie" => kept }, []]
            end)
            got = call("POST", "/as/alice", {}, peer: LAN)
            assert_equal [200, %w[app=1]], [got.status, kept]
            assert_match(/\A__Host-sesam_session=/, got["set-cookie"].last)
        end
    end

    def test_a_head_is_answered_with_no_body
        assert_equal [200, ""], status_and_body("/session", peer: LAN)
        assert_equal [401, ""], status_and_body("/secret")
    end

    private

    def status_and_body(path, **)
        got = call("HEAD", path, **)
        [got.status, got.body]
    end
end
