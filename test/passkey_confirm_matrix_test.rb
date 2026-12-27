# frozen_string_literal: true

require "passkey_answers"
require "web_support"

# Where a passkey confirms, by how passkeys are configured: offered
# only (a proof alone, `accept` without it), neither (no Passkey, the
# challenge 404); an explicit `by:` overriding the default; and a
# sign-in unchanged, accepting passkeys asking no second step.
class PasskeyConfirmMatrixTest < Minitest::Test
    include WebSupport
    include PasskeyAnswers

    BY_PASSWORD = "/by-password"
    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def setup
        super
        @client = WebAuthn::FakeClient.new(ORIGIN)
    end

    def test_offered_only_it_confirms
        @given = { accept: %w[key password], proofs: %w[passkey] }
        signed_in_with_a_passkey
        assert_equal %w[password passkey], told_confirm
        assert_equal 200, confirm_by_passkey,
                     "a passkey offered only did not confirm"
    end

    def test_neither_it_is_not_asked
        @given = { passkey: nil, accept: %w[key password] }
        signed_in_as_alice
        assert_equal %w[password], told_confirm
    end

    def test_an_explicit_by_overrides_the_default
        signed_in_with_a_passkey
        app.post(BY_PASSWORD) do
            sesam_answer({ name: sesam_confirm!(sesam_body, by: %w[password],
                                                            within: 60) })
        end
        assert_equal 403, call(:post, BY_PASSWORD, { credential: asserted })
        assert_equal %w[confirmation_required current],
                     reply.values_at("code", "field"),
                     "an accepted passkey passed over by: password"
    end

    # An app offered, a password sign-in asks it alone: a passkey only
    # accepted is no second proof.
    def test_a_password_sign_in_asks_the_offered_alone
        with_a_passkey_and_an_app
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        assert_equal %w[totp], reply.dig("data", "second"),
                     "an accepted passkey was asked as a second step"
    end

    def test_a_passkey_sign_in_asks_no_second_step
        with_a_passkey_and_an_app
        call(:post, "/session", { credential: answered })
        assert_equal 200, call(:get, "/secret"),
                     "a passkey sign-in was asked a second step"
    end

    private

    def signed_in_with_a_passkey
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        call(:post, "/passkeys", { credential: created(@client) })
    end

    # alice's passkey registered, then an app of hers enrolled and
    # offered, and her browser signed out.
    def with_a_passkey_and_an_app
        @given = { proofs: %w[totp], totp: TOTP }
        signed_in_with_a_passkey
        Sesam::Totps.new(@store).enrol("alice",
                                       TOTP.seal("alice", TOTP.generate))
        clear_cookies
    end

    def told_confirm
        call(:get, "/session")
        reply.dig("data", "confirm")
    end

    def asserted
        call(:post, "/session/confirm/challenge")
        @client.get(challenge: reply.dig("data", "challenge"),
                    user_verified: true)
    end

    def confirm_by_passkey
        call(:post, "/confirm", { credential: asserted })
    end
end
