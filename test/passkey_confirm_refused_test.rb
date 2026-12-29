# frozen_string_literal: true

require "web_support"

# A passkey refused at a confirmation is passkey_refused, a way in's
# own refusal, as a wrong password there is current_password_refused;
# refused as a sign-in's second step, it is still second_refused.
class PasskeyConfirmRefusedTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { second: %w[passkey] }
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        assert_equal 201, call(:post, "/passkeys", { credential: made })
    end

    def test_a_wrong_assertion_at_a_confirmation_is_passkey_refused
        call(:post, "/session/confirm/challenge")
        got = wrong(@client.get(challenge: reply.dig("data", "challenge"),
                                user_verified: true))
        assert_equal 403, call(:post, "/confirm", { credential: got })
        assert_equal "passkey_refused", reply["code"]
    end

    # A malformed one spends its ceremony alone, the refusal's own
    # cleanup: its cookie dropped on the 403.
    def test_a_malformed_assertion_s_refusal_drops_the_ceremony_s_cookie
        call(:post, "/session/confirm/challenge")
        assert_equal 403, call(:post, "/confirm", { credential: "garbled" })
        assert_match(/\A__Host-sesam_ceremony_confirm=;.*max-age=0/,
                     last_response.headers["set-cookie"])
    end

    def test_a_wrong_assertion_at_a_second_step_is_second_refused
        clear_cookies
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        pending = reply.dig("data", "pending")
        call(:post, "/session/second/challenge", { pending: })
        got = wrong(@client.get(challenge: reply.dig("data", "challenge")))
        assert_equal 403, call(:post, "/session/second",
                               { pending:, credential: got })
        assert_equal "second_refused", reply["code"]
    end

    private

    # `got` with a signature that does not verify.
    def wrong(got)
        got["response"]["signature"] = "AAAA"
        got
    end
end
