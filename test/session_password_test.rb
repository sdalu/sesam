# frozen_string_literal: true

require "web_support"

# A password changed in a browser: only with the current one, ending
# the other sessions and not this one, as text and long enough; and
# none set for the LAN, which has no name.
class SessionPasswordTest < Minitest::Test
    include WebSupport

    # Changed here, the password ends the other sessions, not this one.
    def test_a_password_changed_keeps_this_session
        signed_in_as_alice
        before = users.gens("alice").sessions
        travel(1) do
            call(:put, "/session/password",
                 { current: PASSWORD, password: "z" * 12 })
            assert_equal 200, call(:get, "/secret")
            refute_equal before, users.gens("alice").sessions
        end
        assert_equal [:notify, "alice", :password_set], @told.last
    end

    def test_a_password_changed_with_the_current_one
        signed_in_as_alice
        wrong = { current: "not the password", password: "x" * 12 }
        assert_refusal 403, "current_password_refused",
                       call(:put, "/session/password", wrong)
        assert_refusal 422, "password_too_short",
                       call(:put, "/session/password",
                            { current: PASSWORD, password: "short" })
        assert_equal 200, call(:put, "/session/password",
                               { current: PASSWORD, password: "y" * 12 })
        assert users.password_match?("alice", "y" * 12)
    end

    # The LAN has no name to set a password for.
    def test_the_lan_has_no_password
        assert_equal 200, call(:get, "/session", peer: LAN)
        assert_equal({ "name" => "lan:#{LAN}", "via" => "lan",
                       "how" => "lan", "by" => nil,
                       "password" => false, "confirm" => [],
                       "origin" => ORIGIN,
                       "sign_in" => %w[password passkey] }, reply["data"])
        assert_refusal 403, "user_required",
                       call(:put, "/session/password", { password: "y" * 12 },
                            peer: LAN)
    end

    # A password is text: anything else is refused, as an invitation does.
    def test_a_password_changed_to_no_text_is_refused
        signed_in_as_alice
        assert_refusal 422, "password_missing",
                       call(:put, "/session/password",
                            { current: PASSWORD,
                              password: { "a" => 1_234_567 } })
        assert users.password_match?("alice", PASSWORD)
    end
end
