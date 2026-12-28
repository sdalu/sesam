# frozen_string_literal: true

require "delegate"
require "minitest/mock"

require "web_support"

# Time as admission and a spend read it: a session issued more than
# Spent::SKEW ahead of the server's clock is refused, as a token is
# (it would stay fresh for as long); and a token's spend judges its
# lapse at the moment it holds the transaction, not before it waited
# for the lock.
class SkewAdmissionTest < Minitest::Test
    include WebSupport

    SKEW = Sesam::Spent::SKEW

    # A store whose transactions begin `wait` seconds after they are
    # asked (another writer holding the lock), on the clock `clock`
    # (a one-element Array, the time now).
    class Waiting < SimpleDelegator
        def initialize(store, clock, wait)
            super(store)
            @clock = clock
            @wait = wait
        end

        def transaction(&)
            @clock[0] += @wait
            __getobj__.transaction(&)
        end
    end

    def test_a_session_issued_past_the_skew_ahead_is_refused
        ahead = cookie_env("alice", now: Time.now + SKEW + 60)
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret", **ahead),
                       "a session issued in the future admitted"
    end

    def test_a_session_issued_within_the_skew_ahead_is_admitted
        ahead = cookie_env("alice", now: Time.now + SKEW - 60)
        assert_equal 200, call(:get, "/secret", **ahead)
    end

    def test_a_spend_judges_the_lapse_once_it_holds_the_lock
        tokens = session.tokens
        start = Time.now
        token = tokens.issue("app.email", "alice", store: @store, now: start,
                                                   seconds: 60)
        clock = [start]
        Time.stub(:now, -> { clock[0] }) do
            late = Waiting.new(@store, clock, 120)
            assert_nil tokens.spend!("app.email", token, store: late),
                       "a token lapsed while its spend waited was spent"
        end
    end
end
