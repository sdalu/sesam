# frozen_string_literal: true

require "passkey_answers"
require "web_support"

# A passkey signs in only when its authenticator verified its user (a
# PIN, a finger): asked for "required", checked at POST /session. A
# device that was only touched proves possession, which is a second
# proof's, not a way in alone.
class PasskeyUserVerifiedTest < Minitest::Test
    include WebSupport

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
    end

    def test_the_options_require_user_verification
        assert_equal 200, call(:post, "/session/challenge")
        assert_equal "required", reply.dig("data", "userVerification"),
                     "sign-in options did not require user verification"
    end

    def test_an_assertion_without_user_verification_is_refused
        registered
        assert_equal 403, sign_in(user_verified: false),
                     "a passkey signed in without user verification"
        assert_equal "passkey_refused", reply["code"]
        refute_match(/__Host-sesam_session=[^;]/,
                     last_response.headers["Set-Cookie"].to_s)
    end

    def test_an_assertion_with_user_verification_signs_in
        registered
        assert_equal 200, sign_in(user_verified: true)
        assert_equal "alice", reply.dig("data", "name")
    end

    # A passkey's registration requires it too: one kept without it
    # could never sign in (a security key, a second proof, is
    # registered without: PasskeyRegistrationVerifiedTest).
    def test_registration_requires_user_verification
        users.password!("alice", PASSWORD)
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        assert_equal "required",
                     reply.dig("data", "authenticatorSelection",
                               "userVerification")
    end

    private

    # alice's passkey, registered by an invitation, no one signed in.
    def registered
        token = users.invite("alice")
        call(:post, "/session/invite/challenge", { token: })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/session/invite/passkey", { token:, credential: made })
        clear_cookies
    end

    def sign_in(user_verified:)
        call(:post, "/session/challenge")
        got = @client.get(challenge: reply.dig("data", "challenge"),
                          user_verified:,
                          user_handle: PasskeyAnswers.handle("alice"))
        call(:post, "/session", { credential: got })
    end
end
