# frozen_string_literal: true

require "json"
require "openssl"
require "rack/lint"
require "rack/mock_request"

require "test_helper"
require "suite_policies"
require "sesam/passkey"
require "sesam/web"

# An Endpoint answers sesam's own routes by itself (Endpoint#call),
# with no framework around it: the route run behind the gate, a
# refusal rendered, the headers its Output wrote once each (several
# Set-Cookie lines, a 401's WWW-Authenticate, a 429's Retry-After),
# `Cache-Control: no-store` on its own answers alone, a HEAD answered
# as its GET with no body; any other request is not its own (nil).
class EndpointCallTest < Minitest::Test
    HOST     = "app.example.org"
    ORIGIN   = "https://#{HOST}".freeze
    LAN      = "192.0.2.10"
    WAN      = "203.0.113.7"
    PASSWORD = "a long enough password"

    def setup
        @store = TestStore.fresh
        Sesam::Users.new(@store).add("alice")
        @endpoint = Sesam::Web::Endpoint.new(settings: settings)
    end

    def test_a_route_of_the_application_s_is_not_its_own
        assert_nil @endpoint.call(env("GET", "/secret"))
        assert_nil @endpoint.call(env("GET", "/session/"))
        assert_nil @endpoint.call(env("OPTIONS", "/session"))
    end

    def test_a_route_is_answered_with_no_store
        got = call("GET", "/session", peer: LAN)
        assert_equal 200, got.status
        assert_equal "lan:#{LAN}", JSON.parse(got.body).dig("data", "name")
        assert_equal ["application/json", got.body.bytesize.to_s, "no-store"],
                     got.headers.values_at("content-type", "content-length",
                                           "cache-control")
    end

    def test_a_head_is_its_get_with_no_body
        get = call("GET", "/session", peer: LAN)
        head = call("HEAD", "/session", peer: LAN)
        assert_equal [200, ""], [head.status, head.body]
        assert_equal get.headers.to_h, head.headers.to_h
    end

    def test_a_refusal_of_the_gate_is_rendered
        got = call("GET", "/session")
        assert_equal [401, "sign_in_required"], said(got)
        assert_equal ['Bearer realm="app"', "no-store"],
                     got.headers.values_at("www-authenticate", "cache-control")
    end

    def test_a_cross_site_write_is_refused_before_the_route
        got = call("POST", "/session/password",
                   { name: "alice", password: PASSWORD },
                   "HTTP_SEC_FETCH_SITE" => "cross-site")
        assert_equal [403, "cross_origin"], said(got)
    end

    def test_an_open_route_admits_no_one_first
        got = call("DELETE", "/session")
        assert_equal 200, got.status
        assert_match(/\A__Host-sesam_session=;.*max-age=0/, got["set-cookie"])
    end

    def test_too_many_tries_say_when_to_come_back
        Sesam::Users.new(@store).password!("alice", PASSWORD)
        got = nil
        6.times do
            got = call("POST", "/session/password",
                       { name: "alice", password: "no" })
        end
        assert_equal 429, got.status
        assert_match(/\A\d+\z/, got.headers["retry-after"])
        assert_equal "no-store", got.headers["cache-control"]
    end

    def test_a_ceremony_s_cookie_is_dropped_on_its_refusal
        begun = call("POST", "/session/challenge", {}).headers["set-cookie"]
        cookie = begun[/\A__Host-sesam_ceremony_sign_in=[^;]*/]
        got = call("POST", "/session", { credential: {} },
                   "HTTP_COOKIE" => cookie)
        assert_equal [403, "passkey_refused"], said(got)
        assert_match(/\A__Host-sesam_ceremony_sign_in=;.*max-age=0/,
                     got.headers["set-cookie"])
    end

    # Each cookie written its own Set-Cookie line, in the order written,
    # a header written twice once, at its first place.
    def test_the_headers_are_written_once_each
        output = Sesam::Web::Output.new
        output.headers("x-one" => "1")
        output.cookie("a", { value: "1" })
        output.cookie("b", { value: "2" })
        output.headers("X-One" => "2")
        output.body = "{}"
        status, headers, = output.answer
        assert_equal [200, [%w[x-one 2], ["set-cookie", %w[a=1 b=2]],
                            %w[content-length 2], %w[cache-control no-store]]],
                     [status, headers.to_a]
    end

    private

    def settings
        given = { app: "app", lan: ["127.0.0.0/8", "192.0.2.0/24"],
                  proxies: [], fresh_for: 600, sign_in: %w[password passkey],
                  session: Sesam::Session.new("s" * 40, lifetime: 3600),
                  passkey: Sesam::Passkey.new(ORIGIN) }
        Sesam::Settings.new(store: ->(&block) { block.call(@store) },
                            **SuitePolicies.laid(given))
    end

    # The Endpoint's answer to `verb` `path` over https from `peer`, as
    # a browser sends it, through Rack::Lint.
    def call(verb, path, body = nil, peer: WAN, **headers)
        app = Rack::Lint.new(@endpoint)
        Rack::MockRequest.new(app).request(
            verb, "https://#{HOST}#{path}",
            input: body && JSON.generate(body),
            "CONTENT_TYPE" => "application/json", "REMOTE_ADDR" => peer,
            **headers
        )
    end

    # A refusal's status and code.
    def said(got) = [got.status, JSON.parse(got.body)["code"]]

    def env(verb, path)
        Rack::MockRequest.env_for("https://#{HOST}#{path}",
                                  method: verb, "REMOTE_ADDR" => LAN)
    end
end
