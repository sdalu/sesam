# frozen_string_literal: true

require "web_support"

# A confirmation's challenge offers only the credentials that can
# confirm (passkeys, registered discoverable): never a security key
# kept for possession, which verifies no user. The second step's,
# asking possession, offers every one.
class ConfirmChallengeIdsTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { proofs: %w[passkey] }
        signed_in_as_alice
        @passkey = registered(true)
        @key = registered(false)
    end

    def test_the_confirmation_offers_the_passkey_alone
        call(:post, "/session/confirm/challenge")
        assert_equal [@passkey], offered,
                     "a security key was offered to confirm"
    end

    def test_the_second_step_offers_the_security_key
        clear_cookies
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        call(:post, "/session/second/challenge",
             { pending: reply.dig("data", "pending") })
        assert_includes offered, @key, "the second step left a key out"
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
        call(:post, "/passkeys", { credential: made })
        made["id"]
    end

    def offered = reply.dig("data", "allowCredentials").map { it["id"] }
end
