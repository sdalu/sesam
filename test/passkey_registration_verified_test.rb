# frozen_string_literal: true

require "web_support"

# A passkey that will be a way in alone (discoverable) is registered
# only where its authenticator verified its user (a PIN, a finger):
# the options ask "required" and the answer is checked for it, so that
# no passkey is kept that could never sign in. A security key kept as
# a second factor (discoverable false) proves possession, and is
# registered without it.
class PasskeyRegistrationVerifiedTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { second: %w[passkey] }
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
    end

    def test_a_passkey_s_options_require_user_verification
        assert_equal "required", asked(discoverable: true),
                     "a passkey's registration did not require it"
    end

    def test_a_security_key_s_options_do_not_require_it
        assert_equal "preferred", asked(discoverable: false),
                     "a security key's registration required it"
    end

    def test_a_passkey_not_user_verified_is_refused
        asked(discoverable: true)
        made = @client.create(challenge: reply.dig("data", "challenge"))
        assert_equal [422, "passkey_not_registered"],
                     [call(:post, "/passkeys", { credential: made }),
                      reply["code"]],
                     "a passkey kept though its user was not verified"
        assert_empty Sesam::Passkeys.new(@store).of("alice")
    end

    def test_a_security_key_not_user_verified_is_kept
        asked(discoverable: false)
        made = @client.create(challenge: reply.dig("data", "challenge"))
        assert_equal 201, call(:post, "/passkeys", { credential: made }),
                     "a security key refused for want of user verification"
    end

    def test_an_invited_passkey_not_user_verified_is_refused
        clear_cookies
        token = users.invite("alice")
        call(:post, "/session/invite/challenge", { token: })
        made = @client.create(challenge: reply.dig("data", "challenge"))
        assert_refusal 422, "passkey_not_registered",
                       call(:post, "/session/invite/passkey",
                            { token:, credential: made }),
                       "an invited passkey kept though not user verified"
    end

    private

    # The user verification the registration options ask for.
    def asked(discoverable:)
        call(:post, "/passkeys/challenge", { current: PASSWORD, discoverable: })
        reply.dig("data", "authenticatorSelection", "userVerification")
    end
end
