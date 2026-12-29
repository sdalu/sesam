# frozen_string_literal: true

require "web_support"

# A session's cookie opens under the path it was given for alone: once
# cookie_path changes, a browser keeps the cookie of the old path beside
# the new one's, and no sign-out reaches it.
class SessionMovedPathTest < Minitest::Test
    include WebSupport

    def test_a_cookie_of_the_old_path_admits_no_one_past_a_sign_out
        old = signed_in_under("/app")
        live = signed_in_under("/")
        assert_equal 200, call(:delete, "/session", nil, "HTTP_COOKIE" => live)
        assert_equal 401, call(:get, "/session", nil, "HTTP_COOKIE" => old),
                     "the cookie of the old path signed in again"
    end

    # A browser sends the cookie of the longer path first.
    def test_a_dead_cookie_before_a_live_one_hides_nothing
        old = signed_in_under("/app")
        users.end_sessions!("alice")
        live = signed_in_under("/")
        assert_equal 200, call(:get, "/session", nil,
                               "HTTP_COOKIE" => "#{old}; #{live}"),
                     "a cookie of the old path hid the live one"
        assert_equal "alice", reply.dig("data", "name")
    end

    private

    # Names of the application's own, which go under any path.
    def session
        Sesam::Session.new(SECRET, lifetime: 3600, cookie: "app_session",
                                   ceremony: "app_ceremony")
    end

    # alice signed in by password, the application served under
    # `cookie_path`: her session's cookie.
    def signed_in_under(cookie_path)
        app.set :test_settings, settings(cookie_path:)
        signed_in_as_alice
        clear_cookies
        last_response.headers["set-cookie"][/\Aapp_session=[^;]*/]
    end
end
