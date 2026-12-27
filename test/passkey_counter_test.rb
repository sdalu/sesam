# frozen_string_literal: true

require "test_helper"

require "sesam/passkey"
# fake_client reaches for Forwardable without requiring it.
require "forwardable"
require "webauthn/fake_client"

# What the webauthn gem does with the counter Passkeys keeps: an
# assertion whose counter does not grow past the one kept is refused
# (nil), unless both are zero, as a synced passkey's stay; the counter
# kept is the one last seen.
class PasskeyCounterTest < Minitest::Test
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
    end

    def test_a_counter_that_grows_is_kept
        assert_equal "alice", sign_in(5)
        assert_equal [5], @keys.of("alice").map(&:sign_count)
    end

    def test_a_counter_that_does_not_grow_is_refused
        sign_in(5)
        assert_nil sign_in(5), "a counter repeated passes"
        assert_nil sign_in(4), "a counter going back passes"
    end

    def test_zero_forever_passes
        2.times { assert_equal "alice", sign_in(0) }
    end

    private

    def sign_in(count)
        options = @passkey.authentication
        got = @client.get(challenge: options.challenge, sign_count: count,
                          user_verified: true)
        @passkey.authenticate!(got, options.challenge, @keys)
    end
end
