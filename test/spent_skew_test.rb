# frozen_string_literal: true

require "test_helper"

# Clocks a little apart: a value spent stays spent a skew (Spent::SKEW)
# past its expiry, so a process whose clock is behind, still taking the
# token, finds it spent; and a token said to have been issued more than
# the skew ahead of now is refused.
class SpentSkewTest < Minitest::Test
    NOW = Time.utc(2026, 11, 15, 12)
    SKEW = Sesam::Spent::SKEW

    def setup
        @store = TestStore.fresh
        Sesam::Users.new(@store).add("alice")
    end

    def spent = Sesam::Spent.new(@store)

    # The tests below read the skew they check: a skew of nothing would
    # pass them all, a row swept the moment it lapses here while a
    # process whose clock is behind still takes its token.
    def test_the_skew_is_minutes
        assert_operator SKEW, :>=, 60
    end

    def test_a_value_stays_spent_a_skew_past_its_expiry
        spent.spend!("abc", expires: NOW + 300, now: NOW)
        last = NOW + 300 + SKEW
        assert spent.spent?("abc", now: last),
               "a value was forgotten within the skew"
        refute spent.spend!("abc", expires: last + 300, now: last),
               "a value spent twice within the skew"
        refute spent.spent?("abc", now: last + 1),
               "a value outlived its expiry and the skew"
    end

    def test_a_row_is_swept_a_skew_past_its_expiry
        spent.spend!("old", expires: NOW + 100, now: NOW)
        spent.spend!("new", expires: NOW + 900, now: NOW + 100 + SKEW)
        assert_equal 2, @store.count(:spent), "a row was swept within the skew"
        spent.spend!("later", expires: NOW + 900, now: NOW + 101 + SKEW)
        assert_equal 2, @store.count(:spent), "a row past the skew was kept"
    end

    def test_a_token_issued_further_ahead_than_the_skew_is_refused
        tokens = Sesam::Tokens.new("s" * 40)
        ahead = tokens.issue("second", "alice", store: @store,
                                                now: NOW + SKEW + 1)
        assert_nil tokens.read("second", ahead, store: @store, now: NOW),
                   "a token issued past the skew ahead was taken"
        within = tokens.issue("second", "alice", store: @store,
                                                 now: NOW + SKEW)
        refute_nil tokens.read("second", within, store: @store, now: NOW),
                   "a token issued within the skew ahead was refused"
    end
end
