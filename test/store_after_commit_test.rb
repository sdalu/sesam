# frozen_string_literal: true

require "test_helper"

# Store#after_commit, on the store SESAM_STORE names: the block runs
# once the outermost transaction keeps its writes, and never where it
# keeps none (a rollback!, an exception); outside a transaction, at
# once.
class StoreAfterCommitTest < Minitest::Test
    def setup = @store = TestStore.fresh

    def test_every_store_answers_after_commit
        assert_includes Sesam::STORE, :after_commit
        assert_respond_to @store, :after_commit
    end

    def test_it_runs_once_the_outermost_transaction_commits
        ran = []
        @store.transaction do
            @store.transaction { @store.after_commit { ran << :kept } }
            assert_empty ran, "ran before the outermost transaction ended"
            Sesam::Users.new(@store).add("a")
        end
        assert_equal [:kept], ran, "not run after the commit"
    end

    def test_it_is_dropped_on_a_rollback
        ran = []
        @store.transaction do
            @store.after_commit { ran << :kept }
            @store.rollback!
        end
        assert_empty ran, "ran though the transaction kept nothing"
    end

    def test_it_is_dropped_on_an_exception
        ran = []
        assert_raises(RuntimeError) do
            @store.transaction do
                @store.after_commit { ran << :kept }
                raise "boom"
            end
        end
        assert_empty ran, "ran though the transaction kept nothing"
        @store.transaction { nil }
        assert_empty ran, "kept for the next transaction"
    end

    def test_outside_a_transaction_it_runs_at_once
        ran = []
        @store.after_commit { ran << :now }
        assert_equal [:now], ran, "not run at once outside a transaction"
    end
end
