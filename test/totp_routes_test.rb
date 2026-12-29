# frozen_string_literal: true

require "web_support"

# An authenticator app (TOTP) where the application offers it: enrolled
# by its first code, nothing kept before; asked as a second proof and
# accepted as a confirmation, each code once; removed, confirmed; and
# dropped by an invitation unless told to keep it.
class TotpRoutesTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def setup
        super
        @given = { second: %w[totp], totp: TOTP }
    end

    def test_an_app_is_enrolled_by_its_first_code
        secret, pending = asked_secret
        assert_nil totps.of("alice")
        assert_equal 403, call(:post, "/totp", { pending:, totp: "000000" })
        assert_equal "second_refused", reply["code"]
        assert_equal 201, call(:post, "/totp",
                               { pending:, totp: code(secret) })
        assert_equal [:notify, "alice", :totp_added], @told.last
    end

    # Kept sealed, never in clear; said enrolled.
    def test_an_enrolment_is_kept_sealed
        secret = enrolled
        call(:get, "/totp")
        assert reply.dig("data", "enrolled")
        refute_includes totps.of("alice").secret, secret
    end

    def test_a_pending_enrolment_serves_once
        secret, pending = asked_secret
        call(:post, "/totp", { pending:, totp: code(secret) })
        assert_refusal 404, "pending_closed",
                       call(:post, "/totp", { pending:, totp: code(secret, 1) })
        assert_equal 409, call(:post, "/totp/secret", { current: PASSWORD })
        assert_equal "totp_enrolled", reply["code"]
    end

    def test_a_sign_in_asks_the_app_and_takes_a_code_once
        secret = enrolled
        clear_cookies
        pending = first_proof
        assert_equal %w[totp], reply.dig("data", "second")
        taken = code(secret, 1)
        assert_equal 200, second(pending, taken)
        assert_equal "password+totp", how
        clear_cookies
        assert_refusal 403, "second_refused", second(first_proof, taken)
    end

    # The code that enrolled the app is spent by it.
    def test_the_code_that_enrolled_the_app_signs_no_one_in
        secret, pending = asked_secret
        taken = code(secret)
        assert_equal 201, call(:post, "/totp", { pending:, totp: taken })
        clear_cookies
        assert_refusal 403, "second_refused", second(first_proof, taken),
                       "the code that enrolled the app served again"
    end

    # By a code of its own: the password, which a guesser may hold,
    # does not take the second proof off.
    def test_an_app_is_removed_confirmed
        secret = enrolled
        assert_refusal 403, "confirmation_required", call(:delete, "/totp", {})
        assert_refusal 403, "confirmation_required",
                       call(:delete, "/totp", { current: PASSWORD })
        assert_equal 200, call(:delete, "/totp", { totp: code(secret, 1) })
        assert_equal [:notify, "alice", :totp_removed], @told.last
        assert_equal 404, call(:delete, "/totp", { current: PASSWORD })
        assert_equal "totp_none", reply["code"]
    end

    # A lost phone never locks its user out: an invitation drops the
    # app, unless the application keeps it.
    def test_an_invitation_drops_the_app
        enrolled
        invited
        assert_nil totps.of("alice")
    end

    def test_an_invitation_keeps_the_app_where_told
        @given[:invitation] = { totp: :keep }
        secret = enrolled
        assert_refusal 403, "confirmation_required", invited
        assert_equal 200, invited(code(secret, 1))
        refute_nil totps.of("alice")
    end

    def test_an_app_not_offered_is_no_route
        @given = {}
        signed_in_as_alice
        assert_equal 404, call(:get, "/totp")
        assert_equal "totp_off", reply["code"]
    end

    def test_an_enrolment_where_no_app_is_offered_is_no_route
        @given = {}
        signed_in_as_alice
        assert_equal 404, call(:post, "/totp", { pending: "x", totp: "1" })
        assert_equal "totp_off", reply["code"]
    end

    private

    def totps = Sesam::Totps.new(@store)

    def code(secret, ahead = 0) = TOTP.code(secret, TOTP.step + ahead)

    # Signed in as alice: her secret asked for.
    def asked_secret
        signed_in_as_alice
        call(:post, "/totp/secret", { current: PASSWORD })
        reply["data"].values_at("secret", "pending")
    end

    # alice enrolled, this step spent: her secret.
    def enrolled
        secret, pending = asked_secret
        call(:post, "/totp", { pending:, totp: code(secret) })
        secret
    end

    def how
        call(:get, "/session")
        reply.dig("data", "how")
    end

    def second(pending, totp)
        call(:post, "/session/second", { pending:, totp: })
    end

    def first_proof
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        reply.dig("data", "pending")
    end

    def invited(totp = nil)
        token = users.invite("alice")
        call(:post, "/session/invite", { token:, password: "n" * 12, totp: })
    end
end
