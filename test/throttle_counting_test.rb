# frozen_string_literal: true

require "passkey_answers"
require "web_support"

# Whom a failed sign-in is counted against, and what lifts it.
class ThrottleCountingTest < Minitest::Test
    include WebSupport

    HOME   = "2001:db8:0:1::10"
    SAME   = "2001:db8:0:1:ffff::77"
    OTHER  = "2001:db8:0:2::10"
    NEW    = "a new password, long enough"

    # One subscriber holds a whole /64: a new address in it is the same
    # guesser, another /64 is someone else.
    def test_an_ipv6_guesser_is_counted_by_its_subscriber_prefix
        users.password!("alice", PASSWORD)
        5.times { sign_in("wrong password!!", peer: HOME) }
        assert_refusal 429, "too_many_tries", sign_in(PASSWORD, peer: SAME)
        assert_equal 200, sign_in(PASSWORD, peer: OTHER)
    end

    # A link spent is proof of who opened it: the name's failures are
    # forgotten from every address, wherever the link was opened; the
    # address's own count stays.
    def test_an_invitation_spent_lifts_the_name_everywhere
        users.password!("alice", PASSWORD)
        5.times { sign_in("wrong password!!") }
        token = users.invite("alice")
        assert_equal 200, call(:post, "/session/invite",
                               { token:, password: NEW }, peer: OTHER)
        assert_equal 200, sign_in(NEW)
    end

    # A spend refused (a password too short) is rolled back, and so is
    # its proof: the lock stays.
    def test_an_invitation_refused_lifts_nothing
        users.password!("alice", PASSWORD)
        5.times { sign_in("wrong password!!") }
        token = users.invite("alice")
        assert_refusal 422, "password_too_short",
                       call(:post, "/session/invite",
                            { token:, password: "short" })
        assert_refusal 429, "too_many_tries", sign_in(PASSWORD)
    end

    # The current password matched in a change is proof, as at sign-in.
    def test_the_current_password_matched_lifts_the_name
        signed_in_as_alice
        4.times { change("not the password") }
        assert_equal 200, change(PASSWORD)
        sign_in("wrong password!!")
        assert_equal 200, sign_in(NEW)
    end

    # A passkey is proof: its owner's failures from here are forgotten.
    def test_a_passkey_sign_in_lifts_the_name_here
        signed_in_as_alice
        client = WebAuthn::FakeClient.new(ORIGIN)
        enrol(client)
        5.times { sign_in("wrong password!!") }
        assert_equal 200, passkey_sign_in(client)
        assert_equal 200, sign_in(PASSWORD)
    end

    # A 429 says the time left, which shrinks as the failures lapse, in
    # the body and in Retry-After alike.
    def test_too_many_tries_says_the_time_left
        clock = Later.new(window: 900)
        @given = { throttle: clock }
        users.password!("alice", PASSWORD)
        5.times { sign_in("wrong password!!") }
        clock.later = 600
        assert_refusal 429, "too_many_tries", sign_in(PASSWORD)
        seconds = reply.dig("values", "seconds")
        assert_includes 300..301, seconds
        assert_equal seconds.to_s, last_response.headers["Retry-After"]
    end

    # A Throttle asked `later` seconds after the failures it counted.
    class Later < Sesam::Throttle
        attr_writer :later

        def retry_in(key, limit, now: Time.now)
            super(key, limit, now: now + @later.to_i)
        end

        def attempt!(key, limit, now: Time.now)
            super(key, limit, now: now + @later.to_i)
        end

        def release!(key, at) = super(key, at + @later.to_i)
    end

    private

    def enrol(client)
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = client.create(challenge: reply.dig("data", "challenge"),
                             user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "phone" })
    end

    def passkey_sign_in(client)
        call(:post, "/session/challenge")
        got = client.get(challenge: reply.dig("data", "challenge"),
                         user_verified: true,
                         user_handle: PasskeyAnswers.handle("alice"))
        call(:post, "/session", { credential: got })
    end

    def change(current)
        call(:put, "/session/password", { current:, password: NEW })
    end

    def sign_in(password, name: "alice", peer: WAN)
        call(:post, "/session/password", { name:, password: }, peer:)
    end
end
