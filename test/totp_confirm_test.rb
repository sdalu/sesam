# frozen_string_literal: true

require "web_support"

# An authenticator app confirming a change (sesam_confirm!): each code
# once, wrong ones counted where they lock no one out elsewhere, and
# no proof spent on a change refused.
class TotpConfirmTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")
    ELSEWHERE = "198.51.100.9"

    # The application asks for the app beside the password, which by
    # default is asked alone (Hooks#sesam_confirm_by).
    def setup
        super
        @given = { second: %w[totp], totp: TOTP }
        app.define_method(:sesam_confirm_by) do |_name, usable, _purpose|
            usable - %w[code fresh]
        end
    end

    def test_the_app_confirms
        secret = enrolled
        call(:get, "/session")
        assert_equal %w[password totp], reply.dig("data", "confirm")
        taken = { totp: code(secret, 1) }
        assert_equal 200, call(:post, "/confirm", taken)
        assert_equal 403, call(:post, "/confirm", taken)
        assert_equal "second_refused", reply["code"]
    end

    # Wrong codes where a session or a key confirms count by name and
    # address only: whoever holds a session left open, or a key, locks
    # no one out elsewhere.
    def test_wrong_confirmations_lock_no_one_out_elsewhere
        secret = enrolled
        5.times { call(:post, "/confirm", { totp: "000000" }) }
        assert_refusal 429, "too_many_tries",
                       call(:post, "/confirm", { totp: "000000" })
        pending = first_proof_elsewhere
        assert_equal 200, call(:post, "/session/second",
                               { pending:, totp: code(secret, 1) },
                               peer: ELSEWHERE)
    end

    # A second app refused spends no proof on the way.
    def test_a_second_app_refused_spends_no_proof
        secret = enrolled
        assert_refusal 409, "totp_enrolled",
                       call(:post, "/totp/secret",
                            kept = { totp: code(secret, 1) })
        assert_equal 200, call(:post, "/confirm", kept)
    end

    private

    def code(secret, ahead = 0) = TOTP.code(secret, TOTP.step + ahead)

    # alice's password given from ELSEWHERE, signed out here: the
    # pending sign-in.
    def first_proof_elsewhere
        clear_cookies
        call(:post, "/session/password",
             { name: "alice", password: PASSWORD }, peer: ELSEWHERE)
        reply.dig("data", "pending")
    end

    # alice signed in and enrolled, this step spent: her secret.
    def enrolled
        signed_in_as_alice
        call(:post, "/totp/secret", { current: PASSWORD })
        secret, pending = reply["data"].values_at("secret", "pending")
        call(:post, "/totp", { pending:, totp: code(secret) })
        secret
    end
end
