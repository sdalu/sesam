# frozen_string_literal: true

require "test_helper"

# A change of many rows at once, on either store: none, some or all of
# a table, how many said, and the others as they were, rows alike in
# every value but their key told apart.
class BulkChangesTest < Minitest::Test
    def setup
        @store = TestStore.fresh
        20.times do |at|
            @store.insert(:spent, { digest: "d#{at}", expires_at: at })
        end
    end

    def test_rows_below_a_bound_are_deleted
        { 0 => 20, 7 => 13, 20 => 0 }.each do |bound, left|
            gone = @store.count(:spent) - left
            assert_equal gone, @store.delete_before(:spent, :expires_at, bound)
            assert_equal ((20 - left)...20).to_a, moments
        end
    end

    def test_rows_that_match_are_changed
        assert_equal 0, @store.update(:spent, { expires_at: 9 }, digest: "none")
        assert_equal 1, @store.update(:spent, { expires_at: 90 }, digest: "d3")
        assert_equal [0, 1, 2, *4..19, 90], moments
        assert_equal 20, @store.update(:spent, { expires_at: 5 })
        assert_equal [5], moments.uniq
    end

    def test_rows_that_match_are_deleted
        @store.update(:spent, { expires_at: 5 }, digest: "d1")
        assert_equal 2, @store.delete(:spent, expires_at: 5)
        assert_equal 18, @store.count(:spent)
        assert_equal 18, @store.delete(:spent)
    end

    private

    def moments
        @store.all(:spent, order: [:expires_at]).map { it[:expires_at] }
    end
end
