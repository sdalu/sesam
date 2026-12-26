# frozen_string_literal: true

require "test_helper"

require "sesam/passkey"
# fake_client reaches for Forwardable without requiring it.
require "forwardable"
require "webauthn/fake_client"

# The user handle an authenticator returns names the credential's owner:
# one naming another user is refused, and signing in (stored) needs one,
# as every discoverable credential gives it. A security key kept as a
# second proof may return none.
class PasskeyUserHandleTest < Minitest::Test
    ORIGIN = "https://app.example.org"

    def setup
        @store = TestStore.fresh
        %w[alice bruno].each { Sesam::Users.new(@store).add(it) }
        @keys = Sesam::Passkeys.new(@store)
        @passkey = Sesam::Passkey.new(ORIGIN)
        @client = WebAuthn::FakeClient.new(ORIGIN)
        options = @passkey.registration_for("alice", @keys)
        made = @client.create(challenge: options.challenge)
        @passkey.register!("alice", made, options.challenge, @keys)
    end

    def test_another_user_s_handle_is_refused
        assert_nil answer(handle("bruno"), stored: true),
                   "a sign-in took bruno's handle for alice's credential"
        assert_nil answer(handle("bruno")),
                   "a proof took bruno's handle for alice's credential"
    end

    def test_signing_in_needs_a_handle
        assert_nil answer(nil, stored: true), "a sign-in took no handle"
    end

    def test_the_owner_s_handle_or_none_for_a_proof
        assert_equal "alice", answer(handle("alice"), stored: true)
        assert_equal "alice", answer(nil)
    end

    private

    # The handle registration gave `name`, as the authenticator keeps it.
    def handle(name) = OpenSSL::Digest.digest("SHA256", "sesam/#{name}")

    def answer(user_handle, stored: false)
        options = @passkey.authentication
        got = @client.get(challenge: options.challenge, user_handle:,
                          user_verified: true)
        @passkey.authenticate!(got, options.challenge, @keys,
                               user_verification: true, stored:)
    end
end
