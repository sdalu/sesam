# frozen_string_literal: true

require "web_support"

# What a request wrote of its answer reaches it once every filter of
# the application's ran (SinatraExtension::Dispatch, as it ends):
# a refusal keeps its no-store under a cache policy an after filter
# set, and a sign-in an after filter made sets its cookie.
class SinatraAfterFiltersTest < Minitest::Test
    include WebSupport

    def test_a_refusal_keeps_no_store_under_a_filter_s_cache_policy
        app.after { cache_control :public }
        app.get("/mine") { sesam.answer({ user: sesam.user! }) }
        assert_refusal 403, "user_required", call(:get, "/mine", peer: LAN)
        assert_equal "no-store", last_response.headers["cache-control"]
    end

    def test_a_sign_in_made_in_an_after_filter_sets_its_cookie
        app.post("/late") { "ok" }
        app.after("/late") do
            sesam.sign_in("alice", how: "as", by: sesam.who)
        end
        assert_equal 200, call(:post, "/late", {}, peer: LAN)
        assert_match(/\Asesam_session=/, last_response.headers["set-cookie"])
    end

    # An after filter's halt is a normal end: what it wrote before it
    # reaches the answer.
    def test_an_after_filter_s_halt_keeps_its_sign_in
        app.post("/late") { "ok" }
        app.after("/late") do
            sesam.sign_in("alice", how: "as", by: sesam.who)
            halt 200
        end
        assert_equal 200, call(:post, "/late", {}, peer: LAN)
        assert_match(/\Asesam_session=/, last_response.headers["set-cookie"])
    end

    # A 304 an after filter halts (last_modified) carries no
    # Content-Type, the route's write of one included: read off the
    # application's own answer, since Rack::Test's response drops it.
    def test_a_304_an_after_filter_halts_carries_no_content_type
        stamp = Time.utc(2026, 1, 1)
        app.get("/dated") { sesam.answer({}) }
        app.after("/dated") { last_modified stamp }
        env = Rack::MockRequest.env_for(
            "https://#{HOST}/dated",
            **from(LAN, "HTTP_IF_MODIFIED_SINCE" => stamp.httpdate)
        )
        status, headers, = WebSupport.bind(app).call(env)
        assert_equal [304, nil], [status, headers["content-type"]]
    end
end
