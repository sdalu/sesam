# frozen_string_literal: true

require "test_helper"

require "sesam/passkey"
# fake_client reaches for Forwardable without requiring it.
require "forwardable"
require "webauthn/fake_client"

# Passkey#authentication and #authenticate! prove the person: their
# options require user verification and their check refuses an
# assertion without it, with nothing to say otherwise. Possession of a
# device alone, a second step's, is its own call: #possession for the
# options, #possessed! for the check.
class PasskeyPossessionTest < Minitest::Test
    ORIGIN = "https://app.example.org"

    def setup
        store = TestStore.fresh
        Sesam::Users.new(store).add("alice")
        @keys = Sesam::Passkeys.new(store)
        @passkey = Sesam::Passkey.new(ORIGIN)
        @client = WebAuthn::FakeClient.new(ORIGIN)
        options = @passkey.registration_for("alice", @keys)
        made = @client.create(challenge: options.challenge, user_verified: true)
        @passkey.register!("alice", made, options.challenge, @keys,
                           label: "phone")
        @ids = @keys.of("alice").map(&:id)
    end

    def test_authentication_requires_user_verification
        assert_equal "required", @passkey.authentication.user_verification
    end

    def test_authenticate_refuses_an_assertion_without_it
        assert_nil signed_in(false), "a device only touched proved the person"
        assert_equal "alice", signed_in(true)
    end

    def test_possession_asks_no_user_verification
        assert_equal "discouraged",
                     @passkey.possession(allow: @ids).user_verification
    end

    def test_possessed_takes_a_device_only_touched
        assert_equal "alice",
                     answer(@passkey.possession(allow: @ids), false) { |got|
                         @passkey.possessed!(*got)
                     }
    end

    private

    def signed_in(verified)
        answer(@passkey.authentication, verified) do |got|
            @passkey.authenticate!(*got)
        end
    end

    # What the block answers for an assertion over `options`, its user
    # `verified` or not, given [credential, challenge, keys].
    def answer(options, verified)
        got = @client.get(challenge: options.challenge,
                          user_verified: verified)
        yield [got, options.challenge, @keys]
    end
end
