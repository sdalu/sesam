# frozen_string_literal: true

require "web_support"

# A sensitive change confirmed (sesam_confirm!) as a password change
# is: by the current password where there is one, by a fresh proof
# where there is none to give.
class ConfirmTest < Minitest::Test
    include WebSupport

    def test_a_password_user_confirms_by_their_password
        signed_in_as_alice
        assert_equal 200, confirm(PASSWORD)
        assert_equal "alice", reply.dig("data", "name")
        assert_equal 403, confirm("not the password")
        assert_equal "current_password_refused", reply["code"]
    end

    # Not given, it is asked for, saying by what.
    def test_a_password_not_given_is_asked_for
        signed_in_as_alice
        assert_equal 403, confirm(nil)
        assert_equal ["confirmation_required", "current",
                      { "by" => "password" }],
                     reply.values_at("code", "field", "values")
    end

    # A new password refused is said before the current one is
    # checked: a change that cannot be made spends no proof.
    def test_a_new_password_refused_spends_no_proof
        signed_in_as_alice
        assert_equal 422, call(:put, "/session/password",
                               { current: "not the password",
                                 password: "short" })
        assert_equal "password_too_short", reply["code"]
    end

    # A password not given is no guess: never counted, so a page that
    # forgot it spends no try.
    def test_no_password_given_is_not_counted
        signed_in_as_alice
        6.times { confirm(nil) }
        assert_equal 200, confirm(PASSWORD)
        assert_equal 403, confirm(1234)
        assert_equal "confirmation_required", reply["code"]
    end

    # The password is a proof of the moment: the session's age is not
    # asked.
    def test_the_password_needs_no_fresh_session
        users.password!("alice", PASSWORD)
        stale = held("alice", how: "password", ago: 900)
        assert_equal 200, confirm(PASSWORD, **stale)
        assert_equal 403, confirm("not the password", **stale)
        assert_equal "current_password_refused", reply["code"]
    end

    # Confirmed, the browser keeps the session it had, and the
    # user's others go on.
    def test_a_confirmation_gives_and_ends_no_session
        users.password!("alice", PASSWORD)
        stale = held("alice", how: "password", ago: 300)
        assert_equal 200, confirm(PASSWORD, **stale)
        assert_nil last_response.headers["Set-Cookie"]
        assert_equal 200, call(:get, "/secret", **stale)
    end

    # With no password, a proof of the last `within` seconds.
    def test_no_password_wants_a_fresh_proof
        assert_equal 200, confirm(nil, **held("bruno", how: "passkey", ago: 0))
        stale = held("bruno", how: "passkey", ago: 120)
        assert_equal 403, confirm(nil, **stale)
        assert_equal "proof_required", reply["code"]
    end

    # A password no page offers is not asked for.
    def test_passwords_off_want_a_fresh_proof
        @given = { accept: %w[key passkey] }
        users.password!("alice", PASSWORD)
        assert_equal 200, confirm(nil, **held("alice", how: "passkey", ago: 0))
        assert_equal 403, confirm(PASSWORD,
                                  **held("alice", how: "passkey", ago: 120))
        assert_equal "proof_required", reply["code"]
    end

    def test_the_lan_and_a_marked_session_are_refused
        users.password!("alice", PASSWORD)
        assert_equal 403, confirm(PASSWORD, peer: LAN)
        assert_equal "user_required", reply["code"]
        call(:post, "/as/alice", peer: LAN)
        assert_equal 403, call(:post, "/confirm", { current: PASSWORD })
        assert_equal "proof_required", reply["code"]
    end

    # Wrong passwords here count as a sign-in's: past the limit, the
    # name's password sign-in from this address waits too.
    def test_failures_count_as_a_sign_in_s
        signed_in_as_alice
        5.times { confirm("not the password") }
        assert_equal 429, confirm(PASSWORD)
        assert_equal 429, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
    end

    # A right one before the limit clears the count.
    def test_the_right_password_forgets_the_failures
        signed_in_as_alice
        4.times { confirm("not the password") }
        assert_equal 200, confirm(PASSWORD)
        4.times { confirm("not the password") }
        assert_equal 200, confirm(PASSWORD)
    end

    # GET /session says what confirming takes, as the rule then asks.
    def test_the_page_is_told_what_confirming_takes
        signed_in_as_alice
        assert_equal ["password"], said_confirm
        fresh = held("bruno", how: "passkey", ago: 0)
        assert_equal ["fresh"], said_confirm(**fresh)
        key = { "HTTP_AUTHORIZATION" => "Bearer #{BRUNO}" }
        assert_equal [], said_confirm(**key)
    end

    def test_passwords_off_are_not_asked_for
        @given = { accept: %w[key passkey] }
        users.password!("alice", PASSWORD)
        assert_equal ["fresh"],
                     said_confirm(**held("alice", how: "passkey", ago: 0))
    end

    private

    def said_confirm(**headers)
        clear_cookies unless headers.empty?
        call(:get, "/session", **headers)
        reply.dig("data", "confirm")
    end

    def confirm(current, peer: WAN, **headers)
        call(:post, "/confirm", { current: }, peer:, **headers)
    end

    # A browser holding only `name`'s session, given `ago` seconds ago.
    def held(name, how:, ago:)
        clear_cookies
        @store.update(:users, { sessions_since: 0 }, name:)
        value = session.cookie_for(name, "/", how:,
                                              now: Time.now - ago)[:value]
        { "HTTP_COOKIE" => "sesam_session=#{value}" }
    end
end
