# frozen_string_literal: true

require "test_helper"

# Spending looks at the lapsed entries alone, oldest first, never at
# every entry kept: a burst of tokens must not make each spend slower.
class SpentOrderTest < Minitest::Test
    NOW = Time.utc(2026, 11, 15, 12)

    # A moment that counts how often an age is taken from it.
    class Counted
        attr_reader :ages

        def initialize = @ages = 0

        def -(_other)
            @ages += 1
            0
        end
    end

    def test_a_spend_does_not_look_at_every_entry
        spent = Sesam::Spent.new(window: 300)
        now = Counted.new
        1000.times { spent.spend!("v#{it}", now:) }
        before = now.ages
        spent.spend!("last", now:)
        assert_operator now.ages - before, :<=, 2,
                        "a spend took the age of every entry"
    end

    def test_lapsed_entries_go_oldest_first
        spent = Sesam::Spent.new(window: 300)
        spent.spend!("old", now: NOW)
        spent.spend!("new", now: NOW + 200)
        assert spent.spend!("old", now: NOW + 301), "a lapsed one was kept"
        refute spent.spend!("new", now: NOW + 301), "a live one was dropped"
    end

    # A moment given out of order still lapses by its own age.
    def test_an_entry_given_earlier_lapses_by_its_own_moment
        spent = Sesam::Spent.new(window: 300)
        spent.spend!("late", now: NOW + 200)
        spent.spend!("early", now: NOW)
        assert spent.spend!("early", now: NOW + 301)
        assert spent.spent?("late", now: NOW + 301),
               "the later one lapsed too soon"
    end
end
