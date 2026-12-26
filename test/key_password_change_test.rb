# frozen_string_literal: true

require "web_support"

# A key changing its user's password, the current one given: the
# password changes and the key gets no session, since a key is given
# none; a session would skip any second proof the user set up.
class KeyPasswordChangeTest < Minitest::Test
    include WebSupport

    NEW = "a new password, long enough"

    def test_a_key_changes_the_password_and_gets_no_session
        users.password!("alice", PASSWORD)
        assert_equal 200, call(:put, "/session/password",
                               { current: PASSWORD, password: NEW },
                               "HTTP_AUTHORIZATION" => "Bearer #{ALICE}")
        assert_nil last_response.headers["Set-Cookie"],
                   "a key was given a session"
        assert users.password_match?("alice", NEW), "the password is not set"
    end
end
