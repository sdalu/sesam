# frozen_string_literal: true

require "web_support"

# Every answer of a sesam route says `Cache-Control: no-store`, its
# refusals too, and those the application's own filters raise before
# the route runs (the gate it calls itself): what a sign-in, a session
# or a secret answers must not be kept by a cache on the way or the
# browser's. A declared renderer cannot drop it; a route of the
# application's own keeps the application's policy.
class NoStoreTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    # A renderer saying that what it answers may be kept.
    KEPT = Module.new do
        def answer(data)
            cache_control :public, max_age: 600
            data.to_json
        end
    end

    def setup
        super
        @given = { proofs: %w[totp], totp: TOTP, recovery: true }
    end

    def test_sesam_s_answers_are_not_stored
        assert_no_store 200, :get, "/session", peer: LAN
        signed_in_as_alice
        assert_no_store 200, :post, "/session/password",
                        { name: "alice", password: PASSWORD }
        assert_no_store 200, :post, "/totp/secret", { current: PASSWORD }
        assert_no_store 200, :delete, "/session"
        token = users.invite("alice")
        assert_no_store 200, :post, "/session/invite/check", { token: }
    end

    def test_refusals_are_not_stored
        assert_no_store 401, :get, "/passkeys"
        assert_no_store 403, :post, "/session/password",
                        { name: "alice", password: PASSWORD },
                        "HTTP_SEC_FETCH_SITE" => "cross-site"
        20.times { call(:post, "/session/recover", { who: "carol" }) }
        assert_no_store 429, :post, "/session/recover", { who: "carol" }
    end

    def test_a_declared_renderer_cannot_drop_it
        @app = app.tap { it.set :sesam_replies, KEPT }
        assert_no_store 200, :get, "/session", peer: LAN
    end

    def test_the_application_s_own_routes_keep_their_policy
        app.get("/kept") do
            cache_control :public, max_age: 600
            "kept"
        end
        assert_equal 200, call(:get, "/kept", peer: LAN)
        assert_equal "public, max-age=600",
                     last_response.headers["Cache-Control"],
                     "the application's own policy was replaced"
    end

    private

    # `status` answered for the request, with no-store.
    def assert_no_store(status, verb, path, body = nil, **)
        assert_equal status, call(verb, path, body, **), "#{verb} #{path}"
        assert_equal "no-store", last_response.headers["Cache-Control"],
                     "#{verb} #{path} may be stored"
    end
end
