# frozen_string_literal: true

require "web_support"

# A key changes no password, the current one given: a way in is
# changed by a session (session_required), so that a key left in a
# script never moves the account's way back in, nor gets a session
# that would skip any second proof the user set up.
class KeyPasswordChangeTest < Minitest::Test
    include WebSupport

    NEW = "a new password, long enough"

    def test_a_key_changes_no_password
        users.password!("alice", PASSWORD)
        assert_equal 403, call(:put, "/session/password",
                               { current: PASSWORD, password: NEW },
                               "HTTP_AUTHORIZATION" => "Bearer #{ALICE}")
        assert_equal "session_required", reply["code"]
        assert_nil last_response.headers["Set-Cookie"],
                   "a key was given a session"
        assert users.password_match?("alice", PASSWORD),
               "the password was changed"
    end
end
