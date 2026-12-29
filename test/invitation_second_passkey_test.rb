# frozen_string_literal: true

require "passkey_answers"
require "totp_held"

# A recovery link spent on a passkey (POST /session/invite/passkey)
# where the reset keeps the user's app asks a code of it as a password
# spend does (InvitationSecondTest); a wrong one spends the ceremony
# alone, as a refused answer does. Where a second step asks a passkey,
# a link adds none beside one held (RecoveryPasskeyHeldTest).
class InvitationSecondPasskeyTest < Minitest::Test
    include TotpHeld

    def test_a_recovery_passkey_without_the_code_is_refused
        token = recovery_ceremony
        assert_equal 403, invited_passkey(token)
        assert_equal "confirmation_required", reply["code"]
        refute_nil users.invitation(token), "the invitation was spent"
        assert_empty Sesam::Passkeys.new(@store).of("alice"),
                     "a passkey was kept without the code"
    end

    # The probe's sequence: app enrolled, recovery link, passkey set;
    # with the code, then the passkey signs in.
    def test_a_recovery_passkey_with_the_code_signs_in_after
        token = recovery_ceremony
        assert_equal 201, invited_passkey(token, totp: code)
        clear_cookies
        call(:post, "/session/challenge")
        got = @client.get(challenge: reply.dig("data", "challenge"),
                          user_verified: true,
                          user_handle: PasskeyAnswers.handle("alice"))
        assert_equal 200, call(:post, "/session", { credential: got })
    end

    def test_a_wrong_code_keeps_the_invitation_open
        token = recovery_ceremony
        assert_equal 403, invited_passkey(token, totp: wrong)
        assert_equal "second_refused", reply["code"]
        refute_nil users.invitation(token), "the invitation was spent"
    end

    # The ceremony spent alone is the refusal's own cleanup: its
    # cookie dropped on the 403.
    def test_a_wrong_code_s_refusal_drops_the_ceremony_s_cookie
        token = recovery_ceremony
        assert_equal 403, invited_passkey(token, totp: wrong)
        assert_match(/\A__Host-sesam_ceremony=;.*max-age=0/,
                     last_response.headers["set-cookie"])
    end

    def test_a_wrong_code_spends_the_ceremony_alone
        token = recovery_ceremony
        invited_passkey(token, totp: wrong)
        set_cookie(@held, URI("https://#{HOST}/"))
        invited_passkey(token, totp: code)
        assert_equal [422, "ceremony_closed"],
                     [last_response.status, reply["code"]],
                     "a wrong code left the ceremony open"
    end

    # The ceremony spent already (a wrong code sent twice) or lapsed,
    # the wrong code is what is said, as it is what was counted.
    def test_a_wrong_code_with_no_ceremony_open_is_the_code_s_refusal
        token = recovery_ceremony
        [@held, @held, nil].each do |held|
            held ? set_cookie(held, URI("https://#{HOST}/")) : clear_cookies
            assert_refusal 403, "second_refused",
                           invited_passkey(token, totp: wrong)
        end
    end

    # With passkeys off, the spend on one is a route that is not
    # there: 404 passkey_off before the code beside it is checked, a
    # wrong one counted nowhere and never withdrawing the link.
    def test_with_passkeys_off_a_wrong_code_counts_nothing
        @given = @given.merge(sign_in: %w[password], passkey: nil)
        token = users.invite("alice", recovery: true)
        6.times do
            call(:post, "/session/invite/passkey",
                 { token:, credential: {}, totp: wrong })
            assert_refusal 404, "passkey_off"
        end
        assert_equal 0, app.test_settings.throttle.size,
                     "a wrong code was counted"
        refute_nil users.invitation(token), "the link was withdrawn"
    end

    private

    # A recovery link mailed to alice and its passkey ceremony begun:
    # its token; the client answering (@client), its answer (@made)
    # and the ceremony's cookie (@held).
    def recovery_ceremony
        @profiles["alice"] = { email: "alice@example.org" }
        call(:post, "/session/recover", { who: "alice" })
        token = @told.reverse.find { it[0] == :invited }.last
        @client = WebAuthn::FakeClient.new(ORIGIN)
        call(:post, "/session/invite/challenge", { token: })
        @held = last_response["set-cookie"][/__Host-sesam_ceremony=[^;]+/]
        @made = @client.create(challenge: reply.dig("data", "challenge"),
                               user_verified: true)
        token
    end

    def invited_passkey(token, **given)
        call(:post, "/session/invite/passkey",
             { token:, credential: @made, **given })
    end
end
