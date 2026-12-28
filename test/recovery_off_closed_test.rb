# frozen_string_literal: true

require "web_support"

# A recovery link mailed while recovery was on opens nothing once the
# application runs without it (no `recovery:`): its check, its
# passkey's challenge and its spend are refused as a token that opens
# nothing is (404 invitation_closed), each counted as a failed lookup.
# An administrator's invitation still opens.
class RecoveryOffClosedTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { recovery: {} }
        @profiles["alice"] = { email: "alice@example.org" }
        call(:post, "/session/recover", { who: "alice" })
        @token = @told.find { it.first == :invited }.last
        @app = nil
        @given = { limits: { lookups_by_peer: 3 } }
        @off = true
    end

    # Each call once the link is mailed to the application built
    # again, recovery off, from a session of its own (rack-test keeps
    # the app a session first called).
    def call(*, **)
        return super unless @off
        with_session(:off) { super }
    end

    def reply
        return super unless @off
        with_session(:off) { super }
    end

    def test_its_check_is_closed
        assert_closed(:post, "/session/invite/check", { token: @token })
    end

    def test_its_challenge_is_closed
        assert_closed(:post, "/session/invite/challenge", { token: @token })
    end

    def test_its_spend_on_a_password_is_closed
        assert_closed(:post, "/session/invite",
                      { token: @token, password: "z" * 12 })
        refute users.password?("alice"), "the link set a password"
    end

    def test_its_spend_on_a_passkey_is_closed
        assert_closed(:post, "/session/invite/passkey",
                      { token: @token, credential: { id: "x" } })
        assert_empty Sesam::Passkeys.new(@store).of("alice")
    end

    def test_each_refusal_is_a_failed_lookup
        3.times { call(:post, "/session/invite/check", { token: @token }) }
        assert_refusal 429, "too_many_tries",
                       call(:post, "/session/invite/check",
                            { token: users.invite("bruno") }),
                       "a closed link went uncounted"
    end

    def test_an_administrator_s_invitation_still_opens
        assert_equal 200, call(:post, "/session/invite/check",
                               { token: users.invite("bruno") })
    end

    # Recovery off only refuses the link, at request time: the same
    # link, refused while recovery is off, opens again once it is
    # turned on again before it lapses.
    def test_recovery_on_again_opens_it_again
        assert_closed(:post, "/session/invite/check", { token: @token })
        @app = nil
        @given = { recovery: {} }
        @off = false
        with_session(:again) do
            assert_equal 200, call(:post, "/session/invite/check",
                                   { token: @token })
        end
    end

    def test_revoking_the_recovery_links_closes_it
        assert_equal 1, users.revoke_recovery_links!
        @app = nil
        @given = { recovery: {} }
        @off = false
        with_session(:again) do
            call(:post, "/session/invite/check", { token: @token })
            assert_refusal 404, "invitation_closed"
        end
    end

    # An administrator's invitation is no recovery link: kept.
    def test_revoking_keeps_an_administrator_s_invitation
        token = users.invite("bruno")
        users.revoke_recovery_links!
        refute_nil users.invitation(token)
    end

    def test_a_recovery_link_lasts_at_most_a_day
        longest = Sesam::Tokens::LONGEST
        refute_nil users.invite("bruno", recovery: true, seconds: longest)
        assert_raises(ArgumentError) do
            users.invite("bruno", recovery: true, seconds: longest + 1)
        end
    end

    private

    def assert_closed(*)
        assert_equal 404, call(*)
        assert_equal "invitation_closed", reply["code"]
    end
end
