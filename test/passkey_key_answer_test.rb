# frozen_string_literal: true

require "web_support"

# A security key, registered `discoverable: false`, proves possession
# alone: its assertion confirms no change, even one its authenticator
# verified the user for, even given to a challenge it was not offered
# (a client is free to ignore allowCredentials). The passkey beside it
# still confirms.
class PasskeyKeyAnswerTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { second: %w[passkey] }
        signed_in_as_alice
        @passkey = WebAuthn::FakeClient.new(ORIGIN)
        @key = WebAuthn::FakeClient.new(ORIGIN)
        register(@passkey, true)
        register(@key, false)
    end

    def test_a_security_key_assertion_confirms_nothing
        assert_refusal 403, "passkey_refused",
                       call(:post, "/confirm",
                            { credential: assertion_of(@key) })
        assert_refusal 403, "passkey_refused",
                       call(:delete, "/passkeys/#{passkey_id}",
                            { credential: assertion_of(@key) })
        assert_refusal 403, "passkey_refused",
                       call(:post, "/passkeys/challenge",
                            { credential: assertion_of(@key) })
    end

    def test_the_passkey_beside_it_confirms
        assert_equal 200, call(:post, "/confirm",
                               { credential: assertion_of(@passkey) })
    end

    private

    def register(client, discoverable)
        call(:post, "/passkeys/challenge", { current: PASSWORD, discoverable: })
        made = client.create(challenge: reply.dig("data", "challenge"),
                             user_verified: true)
        assert_equal 201, call(:post, "/passkeys", { credential: made })
    end

    def passkey_id
        call(:get, "/passkeys")
        reply["data"].find { it["discoverable"] }["id"]
    end

    def assertion_of(client)
        call(:post, "/session/confirm/challenge")
        client.get(challenge: reply.dig("data", "challenge"),
                   user_verified: true)
    end
end
