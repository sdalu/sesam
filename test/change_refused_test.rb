# frozen_string_literal: true

require "web_support"

# A change of a way in the application rolls back (sesam_changed
# calling store.rollback!): refused, 409 change_refused, nothing kept,
# no session given and the user not told.
class ChangeRefusedTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")
    NEW = "a new password, long enough"

    def setup
        super
        @given = { second: %w[totp], totp: TOTP }
        signed_in_as_alice
    end

    def test_a_password_change_rolled_back_is_refused
        refusing
        assert_refused call(:put, "/session/password",
                            { current: PASSWORD, password: NEW })
        assert_nil last_response.headers["Set-Cookie"], "a session was given"
        assert users.password_match?("alice", PASSWORD), "the change was kept"
    end

    def test_a_passkey_added_rolled_back_is_refused
        refusing
        assert_refused enrol(WebAuthn::FakeClient.new(ORIGIN))
        assert_empty Sesam::Passkeys.new(@store).of("alice")
    end

    def test_a_passkey_removed_rolled_back_is_refused
        enrol(WebAuthn::FakeClient.new(ORIGIN))
        id = reply.dig("data", "id")
        refusing
        assert_refused call(:delete, "/passkeys/#{id}", { current: PASSWORD })
        refute_empty Sesam::Passkeys.new(@store).of("alice")
    end

    def test_an_app_enrolled_rolled_back_is_refused
        refusing
        call(:post, "/totp/secret", { current: PASSWORD })
        secret, pending = reply["data"].values_at("secret", "pending")
        assert_refused call(:post, "/totp",
                            { pending:, totp: TOTP.code(secret, TOTP.step) })
        assert_nil Sesam::Totps.new(@store).of("alice")
    end

    def test_an_app_removed_rolled_back_is_refused
        secret = TOTP.generate
        Sesam::Totps.new(@store).enrol("alice", TOTP.seal("alice", secret))
        refusing
        assert_refused call(:delete, "/totp",
                            { totp: TOTP.code(secret, TOTP.step) })
        refute_nil Sesam::Totps.new(@store).of("alice")
    end

    private

    # From now on the application rolls back every change it is told.
    def refusing
        app.define_method(:sesam_changed) { |_name, store| store.rollback! }
        @told.clear
    end

    def assert_refused(status)
        assert_equal [409, "change_refused"], [status, reply["code"]],
                     "a change rolled back is not refused"
        assert_empty @told, "the user was told"
    end

    def enrol(client)
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = client.create(challenge: reply.dig("data", "challenge"),
                             user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "phone" })
    end
end
