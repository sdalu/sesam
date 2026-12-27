# frozen_string_literal: true

require "totp_held"

# An app keeps its place beside an accepted passkey: at an ordinary
# confirmation it is set aside only where a password can be asked
# instead, as before passkeys confirmed by being accepted, and its
# removal asks the app alone, the passkey not enough.
class PasskeyTotpConfirmTest < Minitest::Test
    include TotpHeld

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
        users.password!("alice", PASSWORD)
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        call(:post, "/session/second",
             { pending: reply.dig("data", "pending"), totp: code })
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        call(:post, "/passkeys", { credential: created(@client) })
    end

    def test_a_password_sets_the_app_aside
        call(:get, "/session")
        assert_equal %w[password passkey], reply.dig("data", "confirm"),
                     "the app was asked beside a password"
    end

    def test_a_passkey_alone_does_not_set_the_app_aside
        users.unpassword!("alice")
        call(:get, "/session")
        assert_equal %w[passkey totp], reply.dig("data", "confirm"),
                     "the app was set aside by a passkey"
    end

    def test_an_app_is_not_removed_by_the_passkey
        assert_equal 403, call(:delete, "/totp", { credential: asserted })
        assert_equal ["confirmation_required", { "by" => "totp" }],
                     reply.values_at("code", "values"),
                     "the app was removable by the passkey"
        refute_nil Sesam::Totps.new(@store).of("alice")
    end

    private

    def asserted
        call(:post, "/session/confirm/challenge")
        @client.get(challenge: reply.dig("data", "challenge"),
                    user_verified: true)
    end
end
