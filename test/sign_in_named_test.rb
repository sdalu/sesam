# frozen_string_literal: true

require "web_support"

# sesam.sign_in signs in the user a name finds, under the spelling
# kept: "ALICE" is alice, and a name nobody holds is a Users::Error
# (user_unknown), never an ArgumentError of the session's.
class SignInNamedTest < Minitest::Test
    include WebSupport

    def test_a_name_in_another_case_signs_in_its_user
        assert_equal 200, call(:post, "/as/ALICE", peer: LAN)
        assert_equal 200, call(:get, "/session")
        assert_equal "alice", reply.dig("data", "name"),
                     "the session is not under the spelling kept"
    end

    def test_a_name_nobody_holds_is_user_unknown
        failed = assert_raises(Sesam::Users::Error) do
            call(:post, "/as/carol", peer: LAN)
        end
        assert_equal :user_unknown, failed.said.code
        assert_nil rack_mock_session.cookie_jar["__Host-sesam_session"]
    end
end
