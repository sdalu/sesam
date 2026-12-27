# frozen_string_literal: true

require "test_helper"

require "sesam/passkey"
# fake_client reaches for Forwardable without requiring it.
require "forwardable"
require "webauthn/fake_client"

# What the gem raises over an answer it cannot read is a bad credential;
# what the store raises is the store's failure, and propagates as it
# is, never answered as a refused passkey.
class PasskeyStoreFailureTest < Minitest::Test
    ORIGIN = "https://app.example.org"

    # The store's own failure, of a class an unreadable answer also
    # raises.
    class Down < ArgumentError; end

    def setup
        @store = TestStore.fresh
        Sesam::Users.new(@store).add("alice")
        @keys = Sesam::Passkeys.new(@store)
        @passkey = Sesam::Passkey.new(ORIGIN)
        @client = WebAuthn::FakeClient.new(ORIGIN)
    end

    def test_a_failed_add_propagates
        failing(:add)
        assert_raises(Down, "a store failure was answered as a refusal") do
            register
        end
    end

    def test_a_failed_seen_propagates
        register
        failing(:seen!)
        assert_raises(Down, "a store failure was answered as a refusal") do
            sign_in
        end
    end

    def test_a_failed_lookup_propagates
        register
        failing(:owner_of)
        assert_raises(Down, "a store failure was answered as a refusal") do
            sign_in
        end
    end

    def test_an_unreadable_answer_is_still_a_refusal
        assert_raises(WebAuthn::Error) do
            @passkey.register!("alice", { "id" => "x" }, "y", @keys)
        end
        assert_nil @passkey.authenticate!({ "id" => "x" }, "y", @keys)
    end

    private

    def failing(method)
        @keys.define_singleton_method(method) { |*, **| raise Down, "down" }
    end

    def register
        options = @passkey.registration_for("alice", @keys)
        made = @client.create(challenge: options.challenge, user_verified: true)
        @passkey.register!("alice", made, options.challenge, @keys)
    end

    def sign_in
        options = @passkey.authentication
        got = @client.get(challenge: options.challenge, user_verified: true)
        @passkey.authenticate!(got, options.challenge, @keys)
    end
end
