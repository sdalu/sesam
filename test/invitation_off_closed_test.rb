# frozen_string_literal: true

require "web_support"

# An administrator's invitation kept from before opens nothing once
# the application runs with sign_in empty, which leaves no invitation
# policy (Settings#policy?): its check and its passkey's challenge are
# refused as a token that opens nothing is (404 invitation_closed),
# before any proof guarding it is asked; its spend finds its route off
# first.
class InvitationOffClosedTest < Minitest::Test
    include WebSupport

    def setup
        super
        @token = users.invite("alice")
        @given = { sign_in: [], passkey: nil }
    end

    def test_its_check_is_closed
        call(:post, "/session/invite/check", { token: @token })
        assert_refusal 404, "invitation_closed"
    end

    def test_its_challenge_is_closed
        call(:post, "/session/invite/challenge", { token: @token })
        assert_refusal 404, "invitation_closed"
    end

    def test_its_spend_sets_nothing
        call(:post, "/session/invite", { token: @token, password: "z" * 12 })
        assert_equal 404, last_response.status
        refute users.password?("alice"), "the invitation set a password"
    end
end
