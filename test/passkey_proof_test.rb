# frozen_string_literal: true

require "web_support"

# Passkeys kept as a proof (Settings#second) rather than a way in.
class PasskeyProofTest < Minitest::Test
    include WebSupport

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
    end

    # Passkeys kept as a proof alone register, but sign no one in.
    def test_a_passkey_as_a_proof_signs_no_one_in
        @given = { sign_in: %w[password], second: %w[passkey] }
        signed_in_as_alice
        assert_equal 201, register
        assert_equal 404, call(:post, "/session/challenge")
        assert_equal "passkey_off", reply["code"]
        assert_refusal 404, "passkey_off",
                       call(:post, "/session", { credential: {} })
    end

    private

    def register
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "phone" })
    end
end
