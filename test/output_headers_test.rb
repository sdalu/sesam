# frozen_string_literal: true

require "web_support"

# Every header an answer carries, in the order it carries them, for the
# answers whose headers a request's Output writes (Request#output,
# SinatraExtension::Dispatch): a refusal by the gate in front of the
# application, by its own route and by sesam's, a refusal counted to
# a 429, a sign-in, an application's own route signing in without
# rendering and after rendering, a ceremony's challenge, its cookie
# dropped when the ceremony is refused, and a sign-out. A cookie's
# values, the length and the wait are masked (VARYING): what is pinned
# is which headers, their order, and their fixed values.
class OutputHeadersTest < Minitest::Test
    include WebSupport

    # A header whose value differs from one run to the next.
    VARYING = %w[content-length retry-after].freeze

    UNADMITTED = [["www-authenticate", 'Bearer realm="app"'],
                  ["x-app-sign-in", "password passkey"]].freeze
    JSON_TYPE = ["content-type", "application/json"].freeze
    LENGTH = ["content-length", "<v>"].freeze
    NO_STORE = %w[cache-control no-store].freeze
    NOSNIFF = %w[x-content-type-options nosniff].freeze
    SESAM = [JSON_TYPE, LENGTH, NO_STORE, NOSNIFF].freeze
    COOKIE = "=<v>; path=<v>; max-age=<v>; secure; httponly; samesite=<v>"
    SESSION = ["set-cookie", "__Host-sesam_session#{COOKIE}"].freeze
    CEREMONY = ["set-cookie", "__Host-sesam_ceremony_sign_in#{COOKIE}"].freeze

    def test_a_refusal_by_sesam_s_route_is_not_stored
        assert_equal 401, call(:get, "/session")
        assert_equal [*UNADMITTED, *SESAM], shown
    end

    # The gate in front of the application's route answers as sesam's
    # route does: its refusal is sesam's answer whole, no-store with it,
    # before Sinatra runs.
    def test_a_refusal_by_the_application_s_gate
        assert_equal 401, call(:get, "/secret")
        assert_equal [*UNADMITTED, *SESAM], shown
    end

    # A refusal the application's own route raises is sesam's answer
    # whole too, in place of Sinatra's.
    def test_a_refusal_by_the_application_s_route
        app.get("/mine") { sesam.answer({ user: sesam.user! }) }
        assert_equal 403, call(:get, "/mine", peer: LAN)
        assert_equal SESAM, shown
    end

    def test_a_refused_password_then_too_many
        users.password!("alice", PASSWORD)
        5.times { wrong }
        assert_equal [403, SESAM], [last_response.status, shown]
        wrong
        assert_equal [429, [["retry-after", "<v>"], *SESAM]],
                     [last_response.status, shown]
        assert_match(/\A\d+\z/, last_response.headers["retry-after"])
    end

    def test_a_sign_in
        assert_equal 200, signed_in_as_alice
        assert_equal [SESSION, *SESAM], shown
    end

    # Signed in by the application's own route, its body its own:
    # Sinatra's answer, then the cookie written over it, then the
    # protections Sinatra adds around it.
    def test_an_application_s_sign_in_without_rendering
        app.post("/plain/:name") do
            sesam.sign_in(params["name"], how: "as", by: sesam.who)
            "ok"
        end
        assert_equal 200, call(:post, "/plain/alice", peer: LAN)
        assert_equal [["content-type", "text/html;charset=utf-8"], LENGTH,
                      SESSION, ["x-xss-protection", "1; mode=block"], NOSNIFF,
                      %w[x-frame-options SAMEORIGIN]], shown
    end

    # Signed in after its answer rendered: the cookie after Sinatra's
    # answer still.
    def test_an_application_s_sign_in_after_rendering
        app.post("/late/:name") do
            api = sesam
            api.answer({}).tap do
                api.sign_in(params["name"], how: "as", by: api.who)
            end
        end
        assert_equal 200, call(:post, "/late/alice", peer: LAN)
        assert_equal [JSON_TYPE, LENGTH, SESSION, NOSNIFF], shown
    end

    def test_a_ceremony_s_challenge_then_its_cookie_dropped
        assert_equal 200, call(:post, "/session/challenge", {})
        assert_equal [CEREMONY, *SESAM], shown
        assert_equal 403, call(:post, "/session", { credential: {} })
        assert_equal [CEREMONY, *SESAM], shown
        assert_match(/\A__Host-sesam_ceremony_sign_in=;.*max-age=0/,
                     last_response.headers["set-cookie"],
                     "the ceremony's cookie not dropped on its refusal")
    end

    def test_a_ceremony_with_no_credential
        assert_equal 422, call(:post, "/session", {})
        assert_equal SESAM, shown
    end

    def test_a_sign_out
        assert_equal 200, call(:delete, "/session")
        assert_equal [SESSION, *SESAM], shown
    end

    private

    def wrong
        call(:post, "/session/password", { name: "alice", password: "no" })
    end

    # The last answer's headers, in order, a cookie's values and
    # VARYING's masked.
    def shown
        last_response.headers.to_h.map do |name, value|
            value = value.gsub(/=[^;\n]*/) { "=<v>" } if name == "set-cookie"
            value = "<v>" if VARYING.include?(name)
            [name, value]
        end
    end
end
