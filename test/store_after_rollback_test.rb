# frozen_string_literal: true

require "test_helper"

# Store#after_rollback, on the store SESAM_STORE names: the block runs
# where the transaction it was registered in keeps none of its writes
# (a rollback!, an exception), never where it commits; outside a
# transaction, never.
class StoreAfterRollbackTest < Minitest::Test
    def setup = @store = TestStore.fresh

    def test_every_store_answers_after_rollback
        assert_includes Sesam::STORE, :after_rollback
        assert_respond_to @store, :after_rollback
    end

    def test_it_runs_on_a_rollback
        ran = []
        @store.transaction do
            @store.after_rollback { ran << :rolled }
            @store.rollback!
        end
        assert_equal [:rolled], ran
    end

    def test_it_runs_on_an_exception
        ran = []
        assert_raises(RuntimeError) do
            @store.transaction do
                @store.after_rollback { ran << :rolled }
                raise "boom"
            end
        end
        assert_equal [:rolled], ran
    end

    def test_it_is_dropped_on_a_commit
        ran = []
        @store.transaction { @store.after_rollback { ran << :rolled } }
        assert_empty ran, "ran though the transaction kept its writes"
    end

    def test_outside_a_transaction_it_never_runs
        ran = []
        @store.after_rollback { ran << :now }
        assert_empty ran, "ran outside a transaction"
    end
end
