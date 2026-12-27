# frozen_string_literal: true

require "passkey_answers"
require "web_support"

# An authenticator's answer altered in any field is a refusal, never an
# error: 403 passkey_refused at sign-in, 422 passkey_not_registered at
# registration, whatever the webauthn gem raised reading it.
class PasskeyGarbledTest < Minitest::Test
    include PasskeyAnswers
    include WebSupport

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
        made = registration_answer
        assert_equal 201, call(:post, "/passkeys", { credential: made })
        call(:delete, "/session")
    end

    def test_a_type_not_public_key_is_refused
        refused_at_sign_in { it["type"] = "x" }
    end

    def test_an_empty_raw_id_is_refused
        refused_at_sign_in { it["rawId"] = "" }
    end

    def test_garbled_authenticator_data_is_refused
        refused_at_sign_in { it["response"]["authenticatorData"] = "AAAA" }
    end

    def test_a_garbled_signature_is_refused
        refused_at_sign_in { it["response"]["signature"] = "AAAA" }
    end

    def test_an_empty_attestation_object_is_not_registered
        signed_in_as_alice
        made = registration_answer
        made["response"]["attestationObject"] = ""
        assert_equal 422, call(:post, "/passkeys", { credential: made }),
                     "an empty attestation object not refused"
        assert_equal "passkey_not_registered", reply["code"]
    end

    private

    def registration_answer
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        @client.create(challenge: reply.dig("data", "challenge"),
                       user_verified: true)
    end

    def refused_at_sign_in
        got = answered
        yield got
        assert_equal 403, call(:post, "/session", { credential: got }),
                     "an altered answer not refused"
        assert_equal "passkey_refused", reply["code"]
    end
end
