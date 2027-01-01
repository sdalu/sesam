# frozen_string_literal: true

require "web_support"
require "passkey_answers"

# A passkey says when it was last accepted: for a sign-in, a second step
# or a confirmation, and by nothing else.
class PasskeyUsedTest < Minitest::Test
    include WebSupport

    LONG_AGO = Time.at(1_000_000_000)

    def test_none_until_it_is_used
        registered
        assert_equal [nil], listed
    end

    def test_a_sign_in_dates_it
        registered
        assert_dated { assert_equal 200, signed_in_by_it }
    end

    # Each use dates it anew, the counter moving or not (a synced
    # passkey's stays at zero).
    def test_each_use_dates_it_anew
        registered
        2.times do
            aged
            assert_dated { assert_equal 200, signed_in_by_it(sign_count: 0) }
        end
    end

    def test_a_confirmation_dates_it
        registered
        assert_dated do
            call(:post, "/session/confirm/challenge")
            given = { credential: asserted, password: "z" * 12 }
            assert_equal 200, call(:put, "/session/password", given)
        end
    end

    def test_a_second_step_dates_it
        @given = { sign_in: %w[password], second: %w[passkey] }
        registered
        clear_cookies
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        pending = reply.dig("data", "pending")
        assert_dated do
            call(:post, "/session/second/challenge", { pending: })
            assert_equal 200, call(:post, "/session/second",
                                   { pending:, credential: asserted })
        end
    end

    # An answer refused (another challenge's) is no use of it.
    def test_an_answer_refused_dates_nothing
        registered
        clear_cookies
        call(:post, "/session/challenge")
        got = @client.get(challenge: Base64.urlsafe_encode64("x" * 32),
                          user_verified: true,
                          user_handle: PasskeyAnswers.handle("alice"))
        assert_equal 403, call(:post, "/session", { credential: got })
        assert_nil kept.used_at
    end

    def test_another_s_passkey_is_not_dated
        registered
        passkeys.add("alice", id: "other", public_key: "pk", sign_count: 0,
                              label: nil)
        signed_in_by_it
        assert_nil passkeys.find("alice", "other").used_at
    end

    private

    # The block's use of the passkey dated within it, in the store and as
    # GET /passkeys says it.
    def assert_dated
        before = Sesam::Stamp.ms(Time.now)
        yield
        used = kept.used_at or flunk("not dated")
        assert_includes before..Sesam::Stamp.ms(Time.now),
                        Sesam::Stamp.ms(used)
        assert_equal [used.xmlschema(3)], listed
    end

    def registered
        signed_in_as_alice
        @client = WebAuthn::FakeClient.new(ORIGIN)
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = created(@client)
        assert_equal 201, call(:post, "/passkeys", { credential: made })
    end

    def signed_in_by_it(**)
        clear_cookies
        call(:post, "/session/challenge")
        call(:post, "/session", { credential: asserted(**) })
    end

    def asserted(**)
        @client.get(challenge: reply.dig("data", "challenge"),
                    user_verified: true,
                    user_handle: PasskeyAnswers.handle("alice"), **)
    end

    # Its last use, and its counter, put back.
    def aged
        @store.update(:passkeys, { used_at: Sesam::Stamp.ms(LONG_AGO),
                                   sign_count: 0 }, user: "alice")
    end

    def listed
        call(:get, "/passkeys")
        reply["data"].map { it.fetch("used_at") }
    end

    def passkeys = Sesam::Passkeys.new(@store)
    def kept = passkeys.of("alice").first
end
