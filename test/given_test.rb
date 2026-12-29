# frozen_string_literal: true

require "web_support"

# What was given on a user's behalf (a session someone acting as them
# holds, a one-shot link, an application's token) ended at once, the
# user's own sessions staying.
class GivenTest < Minitest::Test
    include WebSupport

    def test_a_session_given_on_their_behalf_ends_theirs_stays
        own = cookie("alice", how: "password")
        as = cookie("alice", how: "as", by: "root")
        users.end_given!("alice")
        assert_equal 200, secret(own)
        assert_refusal 401, "sign_in_required", secret(as)
    end

    def test_what_is_pending_is_withdrawn
        link = issued("link", data: "root")
        token = issued("app.email", seconds: 60)
        users.end_given!("alice")
        assert_refusal 404, "token_closed",
                       call(:post, "/session/link", { token: link })
        assert_refusal 404, "token_closed",
                       call(:post, "/email/confirm", { token: }, peer: LAN)
    end

    # Ending their sessions ends all of it too, as before.
    def test_ending_their_sessions_ends_what_was_given
        as = cookie("alice", how: "as", by: "root")
        users.end_sessions!("alice")
        assert_refusal 401, "sign_in_required", secret(as)
    end

    def test_a_user_unknown_is_an_error
        assert_raises(Sesam::Users::Error) { users.end_given!("nobody") }
    end

    private

    def cookie(name, **mark)
        session.cookie_for(name, "/", gens: gens_of(name), **mark)[:value]
    end

    def issued(purpose, **)
        session.tokens.issue(purpose, "alice", store: @store, **)
    end

    def secret(value)
        clear_cookies
        call(:get, "/secret", "HTTP_COOKIE" => "__Host-sesam_session=#{value}")
    end
end
