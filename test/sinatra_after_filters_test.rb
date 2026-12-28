# frozen_string_literal: true

require "web_support"

# What a request wrote of its answer reaches it once every filter of
# the application's ran (SinatraExtension::Mounted, on the way out):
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
end
