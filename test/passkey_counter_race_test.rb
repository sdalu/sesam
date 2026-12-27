# frozen_string_literal: true

require "test_helper"

require "sesam/passkey"
# fake_client reaches for Forwardable without requiring it.
require "forwardable"
require "webauthn/fake_client"

# The counter an assertion is verified against is the one its update
# names: two assertions verified against the same counter, one wins;
# one whose key was removed meanwhile is refused; a counter of zero
# before and after still passes.
class PasskeyCounterRaceTest < Minitest::Test
    ORIGIN = "https://app.example.org"

    # Passkeys whose records read as they were when #freeze! was told,
    # as a second request reading before the first one's write would.
    class Stale < Sesam::Passkeys
        def freeze!(name)
            @kept = of(name).to_h { [it.id, it] }
        end

        def find(name, id) = @kept ? @kept[id.to_s] : super

        def owner_of(id) = @kept ? @kept[id.to_s]&.user : super
    end

    def setup
        store = TestStore.fresh
        Sesam::Users.new(store).add("alice")
        @keys = Stale.new(store)
        @passkey = Sesam::Passkey.new(ORIGIN)
        @client = WebAuthn::FakeClient.new(ORIGIN)
        options = @passkey.registration_for("alice", @keys)
        made = @client.create(challenge: options.challenge, user_verified: true)
        @passkey.register!("alice", made, options.challenge, @keys,
                           label: "phone")
    end

    def test_two_assertions_against_one_counter_one_wins
        @keys.freeze!("alice")
        assert_equal "alice", sign_in(5)
        assert_nil sign_in(6),
                   "an assertion verified against a counter since moved passed"
        assert_equal [5], @keys.of("alice").map(&:sign_count)
    end

    def test_an_assertion_for_a_key_removed_meanwhile_is_refused
        @keys.freeze!("alice")
        @keys.clear("alice")
        assert_nil sign_in(5), "an assertion for a removed key passed"
    end

    def test_zero_before_and_after_still_passes
        @keys.freeze!("alice")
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
