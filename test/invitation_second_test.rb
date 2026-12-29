# frozen_string_literal: true

require "totp_held"

# An invitation whose spend keeps its user's authenticator app (its
# issuer's policy keeps it: a recovery link's always, an
# administrator's where its totp says) is spent only with a code of
# that app in the same body, as a sign-in's second step takes one:
# otherwise a mailbox alone (a recovery link) would set a way in that
# signs in with no second proof, past the app the user set up. On a
# password here; on a passkey, InvitationSecondPasskeyTest.
class InvitationSecondTest < Minitest::Test
    include TotpHeld

    def test_a_recovery_password_asks_the_code
        token = users.invite("alice", recovery: true)
        assert_equal 403, invited_password(token)
        assert_equal %w[confirmation_required totp],
                     reply.values_at("code", "field"), "no code was asked"
        assert_equal({ "by" => "totp" }, reply["values"])
        assert_equal 200, invited_password(token, totp: code)
    end

    def test_a_recovery_password_refuses_a_wrong_code
        token = users.invite("alice", recovery: true)
        assert_equal 403, invited_password(token, totp: wrong)
        assert_equal "second_refused", reply["code"]
        refute_nil users.invitation(token), "the invitation was spent"
    end

    # Spent at the invitation, a code serves no second step after.
    def test_the_code_is_spent
        token = users.invite("alice", recovery: true)
        taken = code
        assert_equal 200, invited_password(token, totp: taken)
        call(:post, "/session/password", { name: "alice", password: "z" * 12 })
        pending = reply.dig("data", "pending")
        assert_refusal 403, "second_refused",
                       call(:post, "/session/second", { pending:, totp: taken })
    end

    # Wrong codes are counted by the invitation: the fifth withdraws
    # it, as a mailed code's last guess spends its token.
    def test_five_wrong_codes_withdraw_the_invitation
        token = users.invite("alice", recovery: true)
        5.times do
            assert_refusal 403, "second_refused",
                           invited_password(token, totp: wrong)
        end
        assert_nil users.invitation(token), "the invitation is still open"
        assert_equal 404, invited_password(token, totp: code)
        assert_equal "invitation_closed", reply["code"]
    end

    # They are the address's failures too, before the invitation's own
    # run out: another address still gives the right code.
    def test_wrong_codes_are_counted_by_address
        @given[:limits] = { sign_in_by_peer: 2 }
        token = users.invite("alice", recovery: true)
        2.times { assert_equal 403, invited_password(token, totp: wrong) }
        assert_refusal 429, "too_many_tries",
                       invited_password(token, totp: code)
        assert_equal 200, invited_password(token, peer: LAN, totp: code)
    end

    # Wrong codes at an invitation are not the sign-in's: its owner's
    # second step is not locked by them.
    def test_wrong_codes_lock_no_sign_in
        users.password!("alice", PASSWORD)
        token = users.invite("alice", recovery: true)
        5.times { invited_password(token, totp: wrong) }
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        pending = reply.dig("data", "pending")
        assert_equal 200, call(:post, "/session/second",
                               { pending:, totp: code }),
                     "the invitation's wrong codes locked the sign-in"
    end

    def test_the_check_says_what_follows
        token = users.invite("alice", recovery: true)
        call(:post, "/session/invite/check", { token: })
        assert_equal %w[totp], reply.dig("data", "second")
        call(:post, "/session/invite/check", { token: users.invite("alice") })
        assert_equal [], reply.dig("data", "second")
    end

    # An administrator's invitation drops the app by default: it asks
    # nothing.
    def test_an_administrator_s_invitation_asks_nothing
        assert_equal 200, invited_password(users.invite("alice"))
    end

    def test_an_administrator_s_invitation_keeping_the_app_asks_it
        @given[:invitation] = { totp: :keep }
        token = users.invite("alice")
        assert_equal 403, invited_password(token)
        assert_equal "confirmation_required", reply["code"]
        assert_equal 200, invited_password(token, totp: code)
    end

    private

    def invited_password(token, peer: WAN, **given)
        call(:post, "/session/invite",
             { token:, password: "z" * 12, **given }, peer:)
    end
end
