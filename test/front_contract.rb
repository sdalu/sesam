# frozen_string_literal: true

require "json"
require "rack/lint"
require "rack/mock_request"

require "test_helper"
require "suite_policies"
require "sesam/passkey"

# How FrontContract calls a front's application (its #built), and
# what it reads of the answers.
module FrontCalls
    HOST     = "app.example.org"
    ORIGIN   = "https://#{HOST}".freeze
    LAN      = "192.0.2.10"
    WAN      = "203.0.113.7"
    PASSWORD = "a long enough password"

    # The streaming body (one answering call, not each) of GET
    # /unchanged's 304 and of GET /upgraded's 101, writing nothing.
    STREAMED = :close.to_proc

    # What the application's POST /broken raises.
    class Broken < StandardError; end

    # What GET /upgraded answers, on every front: {} by `api`, its
    # caller signed in as alice, then a 101 whose body streams.
    def self.upgraded(api)
        api.answer({})
        api.sign_in("alice", how: "as", by: api.who)
        [101, { "connection" => "upgrade", "upgrade" => "echo" }, STREAMED]
    end

    # POST /broken, on every front: `api`'s caller signed in as alice,
    # then Broken raised, `api` noted (#broke).
    def self.broken!(api)
        broke << api
        api.sign_in("alice", how: "as", by: api.who)
        raise Broken
    end

    # The Apis POST /broken was answered by since the last #broken.
    def self.broke = Thread.current[:sesam_test_broke] ||= []

    # How many writes the request of `api` holds pending.
    def self.pending(api) = api.instance_variable_get(:@request).output.pending

    # The headers sesam writes, which every front answers alike; those
    # a framework adds of its own (a protection's, a length) are its
    # framework's.
    SESAM_S = %w[cache-control content-type retry-after set-cookie
                 www-authenticate x-app-sign-in].freeze

    JSON_TYPE = { "content-type" => "application/json" }.freeze
    NO_STORE  = { "cache-control" => "no-store" }.freeze
    UNADMITTED = { "www-authenticate" => 'Bearer realm="app"',
                   "x-app-sign-in" => "password passkey" }.freeze
    SESSION = "__Host-sesam_session=<v>; path=<v>; max-age=<v>; secure; " \
              "httponly; samesite=<v>"

    # alice, with her password; no route reached yet.
    def setup
        @store = TestStore.fresh
        users = Sesam::Users.new(@store)
        users.add("alice")
        users.password!("alice", PASSWORD)
        @reached = []
    end

    # The Settings every front's application is given: passwords and
    # passkeys signing in, the LAN (192.0.2.0/24) trusted; `more` over
    # them.
    def settings(**more)
        given = { app: "app", lan: ["127.0.0.0/8", "192.0.2.0/24"],
                  proxies: [], fresh_for: 600,
                  sign_in: %w[password passkey],
                  passkey: Sesam::Passkey.new(ORIGIN),
                  session: Sesam::Session.new("s" * 40, lifetime: 3600),
                  **more }
        Sesam::Settings.new(store: ->(&block) { block.call(@store) },
                            **SuitePolicies.laid(given))
    end

    def app = @app ||= built(settings, @reached)

    # Its answer to `verb` `path` from `peer`, through Rack::Lint.
    def call(verb, path, body = nil, peer: WAN, **headers)
        Rack::MockRequest.new(Rack::Lint.new(app)).request(
            verb, "https://#{HOST}#{path}",
            input: body && JSON.generate(body),
            "CONTENT_TYPE" => "application/json", "REMOTE_ADDR" => peer,
            **headers
        )
    end

    # alice's sign-in by her password: its Set-Cookie.
    def signed_in
        got = call("POST", "/session/password",
                   { name: "alice", password: PASSWORD })
        assert_equal 200, got.status, "alice's sign-in refused"
        got.headers["set-cookie"]
    end

    # A ceremony's cookie, as its challenge sets it.
    def ceremony
        got = call("POST", "/session/challenge", {})
        assert_equal 200, got.status, "the ceremony's challenge refused"
        got.headers["set-cookie"][/\A__Host-sesam_ceremony_sign_in=[^;]*/]
    end

    # The Set-Cookie of a ceremony begun, of its refusal dropping it,
    # and of a sign-out.
    def cookies_of_a_ceremony_and_a_sign_out
        begun = call("POST", "/session/challenge", {})
        refused = call("POST", "/session", { credential: {} },
                       "HTTP_COOKIE" => begun["set-cookie"][/[^;]*/])
        left = call("DELETE", "/session", nil,
                    "HTTP_COOKIE" => signed_in[/[^;]*/])
        [begun, refused, left].map { it["set-cookie"] }
    end

    def wrong
        call("POST", "/session/password", { name: "alice", password: "no" })
    end

    # A HEAD of `path` answered as its GET, with no body.
    def assert_head(path)
        get = call("GET", path, peer: LAN)
        head = call("HEAD", path, peer: LAN)
        assert_equal [200, ""], [head.status, head.body]
        assert_equal get.headers.to_h, head.headers.to_h
    end

    # `got`'s headers that are sesam's (SESAM_S), a cookie's values and
    # a wait masked.
    def shown(got)
        got.headers.to_h.slice(*SESAM_S).to_h do |name, value|
            next [name, masked(value)] if name == "set-cookie"
            [name, name == "retry-after" ? "<v>" : value]
        end
    end

    # A Set-Cookie value (a line, or an Array of them) with the values
    # of sesam's cookies masked.
    def masked(value)
        return value.map { masked(it) } if value.is_a?(Array)
        return value unless value.start_with?("__Host-sesam_")
        value.gsub(/=[^;]*/) { "=<v>" }
    end

    # The answer to POST /broken: the server's 500, with no header,
    # where Broken leaves the front.
    def broken
        FrontCalls.broke.clear
        call("POST", "/broken", {}, peer: LAN)
    rescue Broken
        Rack::MockResponse.new(500, {}, [])
    end

    # A refusal's status and code.
    def said(got) = [got.status, JSON.parse(got.body)["code"]]
end

# What a request writes through its Api reaches its answer on every
# front (FrontContract's), and what it wrote before an exception
# does not.
module FrontWrites
    include FrontCalls

    # The application's not-found handler answers through the request's
    # Api as a route does: what it wrote is its 404's.
    def test_a_not_found_handler_answers_through_the_api
        got = call("GET", "/nowhere", peer: LAN)
        assert_equal [404, "application/json", { "found" => false }],
                     [got.status, got.headers["content-type"],
                      JSON.parse(got.body)["data"]]
    end

    # A 304 the application answers past a write of the Api's (its
    # Content-Type) carries no Content-Type, which Rack forbids on it
    # (Rack::Lint).
    def test_a_not_modified_answer_carries_no_entity_header
        assert_equal 200, call("GET", "/tagged", peer: LAN).status
        got = call("GET", "/tagged", peer: LAN, "HTTP_IF_NONE_MATCH" => '"v1"')
        assert_equal [304, nil], [got.status, got.headers["content-type"]]
    end

    # So does one whose body streams (answers call, not each), which
    # Rack strips no header of.
    def test_a_not_modified_streaming_answer_carries_no_entity_header
        got = call("GET", "/unchanged", peer: LAN)
        assert_equal [304, nil, nil],
                     [got.status, got.headers["content-type"],
                      got.headers["content-length"]]
    end

    # A 101's body is the connection's, which the server hands it: the
    # application's own, kept as it is (one answering call alone).
    def test_an_upgrade_keeps_its_body
        body = nil
        front = app
        @app = ->(env) { front.call(env).tap { body = it[2] } }
        call("GET", "/upgraded", peer: LAN)
        assert_same STREAMED, body
    end

    # So are its headers, what the request wrote beside them, but an
    # entity's.
    def test_an_upgrade_keeps_its_headers_and_the_request_s_writes
        got = call("GET", "/upgraded", peer: LAN)
        sent = got.headers.to_h.values_at("upgrade", "content-type")
        assert_equal [101, "echo", nil], [got.status, *sent]
        assert_equal SESSION, masked(got.headers["set-cookie"].to_s)
    end

    # A route raising past a sign-in answers no session: none of what
    # it wrote reaches the 500, its framework's or the server's.
    def test_an_exception_after_sign_in_sets_no_session
        got = broken
        assert_equal 500, got.status
        assert_nil got.headers["set-cookie"], "a 500 set a cookie"
        assert_equal ["/broken"], @reached
        assert_equal [0], FrontCalls.broke.map { FrontCalls.pending(it) },
                     "the request holds the writes of the exception's route"
    end

    # What a request wrote of its answer is written once every filter
    # of the application's ran: its Content-Type over the filter's,
    # and the cookie of a sign-in the filter made.
    def test_a_request_s_writes_reach_the_answer_past_the_filters
        got = call("POST", "/late", {}, peer: LAN)
        assert_equal [200, "application/json", SESSION, ["/late"]],
                     [got.status, got.headers["content-type"],
                      masked(got.headers["set-cookie"].to_s), @reached]
    end
end

# What every front of sesam's (SinatraExtension, RackMiddleware,
# RodaPlugin) answers alike: a test class per front includes it and
# builds (#built) the same minimal application on its framework,
# behind sesam with the Settings given, each of its routes writing
# down its path in `reached` once it runs:
#
#   GET /secret   its caller's user (api.user!), gated
#   GET /plain    "plain" as text/plain, no Api asked, gated
#   POST /as      a cookie of its own (pref=1), then its caller signing
#                 in as alice (api.sign_in), answered by api.answer
#   GET /cached   as /secret, under a filter of the application's
#                 (its framework's own, run after the route) setting
#                 Cache-Control: public
#   POST /broken  its caller signing in as alice, then Broken raised
#   POST /late    {} by api.answer, under a filter of the application's
#                 (run after the route) setting Content-Type: text/plain,
#                 then signing its caller in as alice
#   GET /tagged   {} by api.answer, its ETag "v1": a 304 of the
#                 application's to an If-None-Match of it
#   GET /unchanged {} by api.answer, then a 304 of the application's
#                 whose body streams (STREAMED)
#   GET /upgraded  signed in, then a 101 whose body streams
#                 (FrontCalls.upgraded)
#
# answering HEAD as its framework does, any other path a 404 its
# not-found handler answers by api.answer ({ found: false }), an
# exception as its framework does outside development. Every call
# goes through Rack::Lint, over https, as a browser sends it.
module FrontContract
    include FrontWrites

    # A sign-in by sesam's route sets its session's cookie; one by the
    # application's route keeps the application's own cookie before
    # it, each its own Set-Cookie line.
    def test_a_sign_in_s_cookies
        assert_equal SESSION, masked(signed_in)
        got = call("POST", "/as", {}, peer: LAN)
        assert_equal 200, got.status
        assert_equal ["pref=1", SESSION], masked(got.headers["set-cookie"])
    end

    # Each cookie sesam sets or drops is one a browser keeps under a
    # __Host- name: Secure, its path /, no Domain.
    def test_every_cookie_is_one_a_host_name_takes
        lines = [signed_in, *cookies_of_a_ceremony_and_a_sign_out]
        lines.each do |line|
            assert_match(%r{\A__Host-sesam_\w+=[^;]*; path=/;.* secure;}, line)
            refute_match(/domain/i, line)
        end
        assert_equal 4, lines.size
    end

    def test_a_refusal_at_the_gate
        got = call("GET", "/secret")
        assert_equal [401, "sign_in_required"], said(got)
        assert_equal({ **UNADMITTED, **JSON_TYPE, **NO_STORE }, shown(got))
    end

    def test_a_refusal_counted_to_too_many_tries
        5.times { wrong }
        got = wrong
        assert_equal [429, "too_many_tries"], said(got)
        assert_match(/\A\d+\z/, got.headers["retry-after"])
        assert_equal({ "retry-after" => "<v>", **JSON_TYPE, **NO_STORE },
                     shown(got))
    end

    def test_a_ceremony_s_cookie_dropped_on_its_refusal
        got = call("POST", "/session", { credential: {} },
                   "HTTP_COOKIE" => ceremony)
        assert_equal 403, got.status
        assert_match(/\A__Host-sesam_ceremony_sign_in=;.*max-age=0/,
                     got.headers["set-cookie"])
        assert_equal({ "set-cookie" => masked(got.headers["set-cookie"]),
                       **JSON_TYPE, **NO_STORE }, shown(got))
    end

    def test_a_head_of_sesam_s_route_is_its_get_with_no_body
        assert_head("/session")
    end

    def test_a_head_of_the_application_s_route_is_its_get_with_no_body
        assert_head("/plain")
    end

    # sesam's paths match exactly: a trailing slash is no route of
    # sesam's, and none of the application's.
    def test_a_trailing_slash_is_no_route
        got = call("GET", "/session/", peer: LAN)
        assert_equal 404, got.status
        assert_nil got.headers["cache-control"], "answered as sesam's"
    end

    def test_sesam_s_answers_are_not_stored_the_application_s_are
        assert_equal "no-store",
                     call("GET", "/session", peer: LAN).headers["cache-control"]
        got = call("GET", "/plain", peer: LAN)
        assert_equal [200, "plain"], [got.status, got.body]
        assert_nil got.headers["cache-control"], "the application's stored"
    end

    def test_the_application_s_route_is_refused_unsigned
        assert_equal [401, "sign_in_required"], said(call("GET", "/plain"))
        assert_empty @reached, "an unadmitted caller reached the application"
    end

    def test_the_application_s_route_is_served_signed_in
        got = call("GET", "/secret", "HTTP_COOKIE" => signed_in[/\A[^;]*/])
        assert_equal [200, "alice"],
                     [got.status, JSON.parse(got.body).dig("data", "user")]
        assert_equal JSON_TYPE, shown(got)
        assert_equal ["/secret"], @reached
    end

    # The LAN is admitted but is no user: api.user! raises a Refused in
    # the application's route, answered as sesam's refusal.
    def test_a_refused_in_the_application_s_route_is_sesam_s_refusal
        got = call("GET", "/secret", peer: LAN)
        assert_equal [403, "user_required"], said(got)
        assert_equal({ **JSON_TYPE, **NO_STORE }, shown(got))
        assert_equal ["/secret"], @reached
    end

    # A cache policy the application's filter sets is its served
    # answer's; a refusal keeps its no-store under it.
    def test_a_refusal_keeps_no_store_under_the_application_s_policy
        cookie = signed_in[/\A[^;]*/]
        got = call("GET", "/cached", "HTTP_COOKIE" => cookie)
        assert_equal [200, "public"],
                     [got.status, got.headers["cache-control"]]
        got = call("GET", "/cached", peer: LAN)
        assert_equal [403, "user_required"], said(got)
        assert_equal({ **JSON_TYPE, **NO_STORE }, shown(got))
    end

    # Nor does an Origin that is no page's, whatever URI cannot read in
    # it, raise past the gate.
    def test_a_write_of_an_unreadable_origin_is_refused
        ["mailto:x", "ldap:x", "http://[", "http://a b"].each do |origin|
            got = call("POST", "/as", {}, peer: LAN, "HTTP_ORIGIN" => origin)
            assert_equal [403, "cross_origin"], said(got), origin
        end
        assert_empty @reached
    end

    def test_a_cross_site_write_is_refused_before_the_application
        got = call("POST", "/as", {},
                   peer: LAN, "HTTP_SEC_FETCH_SITE" => "cross-site")
        assert_equal [403, "cross_origin"], said(got)
        assert_equal({ **JSON_TYPE, **NO_STORE }, shown(got))
        assert_empty @reached, "a cross-site write reached the application"
    end
end
