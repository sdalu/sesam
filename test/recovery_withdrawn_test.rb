# frozen_string_literal: true

require "totp_held"

# A user changing a way in of their own (a password, a passkey, an
# app) withdraws their open recovery links in the same change: a link
# mailed before, to a mailbox perhaps no longer theirs alone, must not
# undo what they just set. An administrator's invitation stays: it is
# not the mailbox's. Users#recovery_withdrawn! is the same withdrawal
# for the application (an address changed).
class RecoveryWithdrawnTest < Minitest::Test
    include TotpHeld

    CURRENT = { current: PASSWORD }.freeze

    def setup
        super
        signed_in_as_alice
        call(:post, "/session/second", { pending: reply.dig("data", "pending"),
                                         totp: code })
    end

    def test_a_password_change_withdraws_a_recovery_link
        token = users.invite("alice", recovery: true)
        assert_equal 200, call(:put, "/session/password",
                               { **CURRENT, password: "n" * 12 })
        assert_nil users.invitation(token), "the recovery link still opens"
    end

    def test_a_password_change_keeps_an_administrator_s_invitation
        token = users.invite("alice")
        assert_equal 200, call(:put, "/session/password",
                               { **CURRENT, password: "n" * 12 })
        refute_nil users.invitation(token), "the invitation was withdrawn"
    end

    # A change refused withdraws nothing.
    def test_a_refused_change_keeps_the_link
        token = users.invite("alice", recovery: true)
        assert_refusal 403, "current_password_refused",
                       call(:put, "/session/password",
                            { current: "wrong", password: "n" * 12 })
        refute_nil users.invitation(token), "a refused change withdrew it"
    end

    def test_a_passkey_added_withdraws_a_recovery_link
        token = users.invite("alice", recovery: true)
        client = WebAuthn::FakeClient.new(ORIGIN)
        call(:post, "/passkeys/challenge", CURRENT)
        made = client.create(challenge: reply.dig("data", "challenge"),
                             user_verified: true)
        assert_equal 201, call(:post, "/passkeys", { credential: made })
        assert_nil users.invitation(token), "the recovery link still opens"
    end

    def test_a_passkey_removed_withdraws_a_recovery_link
        Sesam::Passkeys.new(@store).add("alice", id: "kept", public_key: "pk",
                                                 sign_count: 0, label: "old")
        token = users.invite("alice", recovery: true)
        assert_equal 200, call(:delete, "/passkeys/kept", CURRENT)
        assert_nil users.invitation(token), "the recovery link still opens"
    end

    def test_an_app_removed_withdraws_a_recovery_link
        token = users.invite("alice", recovery: true)
        assert_equal 200, call(:delete, "/totp", { totp: code(1) })
        assert_nil users.invitation(token), "the recovery link still opens"
    end

    def test_an_app_added_withdraws_a_recovery_link
        Sesam::Totps.new(@store).remove("alice")
        call(:post, "/totp/secret", CURRENT)
        secret, pending = reply["data"].values_at("secret", "pending")
        token = users.invite("alice", recovery: true)
        assert_equal 201, call(:post, "/totp",
                               { pending:, totp: TOTP.code(secret, TOTP.step) })
        assert_nil users.invitation(token), "the recovery link still opens"
    end

    def test_the_application_withdraws_recovery_links_alone
        link = users.invite("alice", recovery: true)
        assert_equal 1, users.recovery_withdrawn!("alice")
        assert_nil users.invitation(link)
        given = users.invite("alice")
        assert_equal 0, users.recovery_withdrawn!("alice")
        refute_nil users.invitation(given), "an administrator's was withdrawn"
    end
end
