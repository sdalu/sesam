# frozen_string_literal: true

require "web_support"

# Signing out everywhere (DELETE /sessions): the signed-in user ends
# every session of theirs, this one included, confirmed as any change
# is, since a stolen cookie alone must not sign the real user out
# everywhere. Another user's sessions go on, a key changes nothing,
# and the application is told once the change is kept.
class SessionsEndedTest < Minitest::Test
    include WebSupport

    CURRENT = { current: PASSWORD }.freeze
    KEY = { "HTTP_AUTHORIZATION" => "Bearer #{ALICE}" }.freeze

    def setup
        super
        signed_in_as_alice
        @own = own_cookie
        @other = cookie_env("alice")
        @bruno = cookie_env("bruno")
        @told.clear
    end

    def test_every_session_of_the_user_ends
        assert_equal 200, call(:delete, "/sessions", CURRENT)
        assert_equal({ "name" => "alice" }, reply["data"])
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret", **@other),
                       "another session of alice's still answers"
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret", **@own),
                       "the caller's own cookie still answers"
    end

    def test_another_user_s_session_goes_on
        call(:delete, "/sessions", CURRENT)
        assert_equal 200, call(:get, "/secret", **@bruno),
                     "bruno's session ended with alice's"
    end

    def test_this_browser_s_cookie_is_cleared
        call(:delete, "/sessions", CURRENT)
        assert_match(/\A__Host-sesam_session=;/,
                     last_response.headers["set-cookie"].to_s,
                     "the browser's cookie left set")
        assert_refusal 401, "sign_in_required", call(:get, "/secret")
    end

    def test_without_the_proof_every_session_goes_on
        assert_equal 403, call(:delete, "/sessions", {})
        assert_equal "confirmation_required", reply["code"]
        assert_equal 403, call(:delete, "/sessions",
                               { current: "not the password" })
        assert_equal "current_password_refused", reply["code"]
        [@own, @other, @bruno].each do |cookie|
            assert_equal 200, call(:get, "/secret", **cookie),
                         "a session ended by a refused change"
        end
        assert_empty @told, "a refused change was told"
    end

    def test_a_key_is_refused
        assert_equal 403, call(:delete, "/sessions", CURRENT, **KEY)
        assert_equal "session_required", reply["code"],
                     "a key ended alice's sessions"
        assert_equal 200, call(:get, "/secret", **@other)
    end

    def test_without_a_session_it_is_refused
        clear_cookies
        assert_refusal 401, "sign_in_required",
                       call(:delete, "/sessions", CURRENT)
    end

    def test_the_notice_is_told_once_after_commit
        call(:delete, "/sessions", CURRENT)
        assert_equal [[:changed, "alice", true],
                      [:notify, "alice", :sessions_ended]], @told,
                     "the notice told other than once, after the change"
    end

    def test_the_confirmation_is_asked_for_its_kind
        told = []
        hooks.define_method(:confirm_by) do |_ctx, _name, usable, kind|
            told << kind
            usable
        end
        call(:delete, "/sessions", CURRENT)
        assert_equal [:sessions_ended], told.uniq,
                     "confirm_by not told :sessions_ended"
    end

    private

    # This browser's session, as its cookie jar holds it.
    def own_cookie
        value = rack_mock_session.cookie_jar["__Host-sesam_session"]
        { "HTTP_COOKIE" => "__Host-sesam_session=#{value}" }
    end
end
