# frozen_string_literal: true

require "web_support"

# A confirmation's challenge for a user with no passkey able to
# confirm (security keys alone, or no credential) is refused, 403
# passkey_none: an empty allowCredentials would let a browser answer
# with any discoverable credential it holds, and the page learns there
# is nothing to confirm with. A user with a passkey is offered it.
class ConfirmChallengeNoneTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { second: %w[passkey] }
        signed_in_as_alice
    end

    def test_a_user_with_security_keys_alone_is_refused
        registered(false)
        assert_equal 403, call(:post, "/session/confirm/challenge")
        assert_equal "passkey_none", reply["code"]
    end

    def test_a_user_with_no_credential_is_refused
        assert_equal 403, call(:post, "/session/confirm/challenge")
        assert_equal "passkey_none", reply["code"]
    end

    def test_a_user_with_a_passkey_is_offered_it
        passkey = registered(true)
        assert_equal 200, call(:post, "/session/confirm/challenge")
        assert_equal [passkey], offered
    end

    private

    # The id of a credential registered by alice, a passkey where
    # `discoverable`, else a security key.
    def registered(discoverable)
        call(:post, "/passkeys/challenge", { current: PASSWORD, discoverable: })
        made = WebAuthn::FakeClient.new(ORIGIN)
                                   .create(challenge: reply.dig("data",
                                                                "challenge"),
                                           user_verified: true)
        assert_equal 201, call(:post, "/passkeys", { credential: made })
        made["id"]
    end

    def offered = reply.dig("data", "allowCredentials").map { it["id"] }
end
