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

    # A renderer of the application's: what it renders is a media type
    # and a body, never a header, so that no-store is still sesam's.
    KEPT = Class.new(Sesam::Web::Replies) do
        def answer(_ctx, data) = ["application/json", data.to_json]
    end

    def setup
        super
        @given = { second: %w[totp], totp: TOTP, recovery: {} }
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
        assert_no_store [401, "sign_in_required"], :get, "/passkeys"
        assert_no_store [403, "cross_origin"], :post, "/session/password",
                        { name: "alice", password: PASSWORD },
                        "HTTP_SEC_FETCH_SITE" => "cross-site"
        20.times { call(:post, "/session/recover", { who: "carol" }) }
        assert_no_store [429, "too_many_tries"], :post, "/session/recover",
                        { who: "carol" }
    end

    def test_a_declared_renderer_cannot_drop_it
        app.set :test_replies, KEPT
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

    # Where the application sets strict_paths false, Sinatra serves
    # sesam's routes with a trailing slash too: those answers are
    # sesam's, not stored either. Strict (Sinatra's default), such a
    # path is no route of sesam's.
    def test_a_trailing_slash_is_sesam_s_where_paths_are_not_strict
        @app = app.tap { it.set :strict_paths, false }
        assert_no_store 200, :get, "/session/", peer: LAN
        assert_no_store [401, "sign_in_required"], :get, "/passkeys/"
    end

    def test_a_trailing_slash_is_no_route_of_sesam_s_where_strict
        app.get("/session/") { "the application's" }
        assert_equal 200, call(:get, "/session/", peer: LAN)
        assert_nil last_response.headers["Cache-Control"],
                   "an application's route taken for sesam's"
    end

    private

    # `answer` (a status, or a refusal's [status, code]) given for the
    # request, with no-store.
    def assert_no_store(answer, verb, path, body = nil, **)
        status, code = answer
        got = call(verb, path, body, **)
        if code
            assert_refusal status, code, got, "#{verb} #{path}"
        else
            assert_equal status, got, "#{verb} #{path}"
        end
        assert_equal "no-store", last_response.headers["Cache-Control"],
                     "#{verb} #{path} may be stored"
    end
end
