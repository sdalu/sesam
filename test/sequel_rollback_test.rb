# frozen_string_literal: true

require "test_helper"

# rollback! where the outermost transaction is the application's, opened
# on its own Sequel database: that one keeps nothing and answers nil, as
# the store's own does, and a savepoint of the application's on the way
# saves none of it.
class SequelRollbackTest < Minitest::Test
    def setup
        @store = TestStore.sequel
        @db = @store.db
        @users = Sesam::Users.new(@store)
    end

    def test_the_application_s_transaction_answers_nil
        ran = []
        got = @db.transaction do
            @users.add("alice")
            @store.after_commit { ran << :commit }
            @store.after_rollback { ran << :rollback }
            @store.rollback!
        end
        assert_nil got
        assert_equal [[], [:rollback]], [@users.names, ran]
    end

    def test_the_store_s_inside_the_application_s_goes_with_it
        got = @db.transaction do
            @users.add("alice")
            @store.transaction { @store.rollback! }
            :never
        end
        assert_nil got
        assert_empty @users.names
    end

    # The savepoint catches Sequel's Rollback, so the block around it
    # goes on, to its end alone: the transaction is undone at its exit.
    def test_a_savepoint_of_the_application_s_saves_nothing
        ran = []
        got = @db.transaction do
            @users.add("alice")
            @store.after_commit { ran << :commit }
            assert_nil(@db.transaction(savepoint: true) { @store.rollback! })
            @users.add("bruno")
            :went_on
        end
        assert_equal [:went_on, [], []], [got, @users.names, ran]
    end

    def test_one_inside_the_store_s_transaction_saves_nothing
        @store.transaction do
            @users.add("alice")
            @db.transaction(savepoint: true) { @store.rollback! }
        end
        assert_empty @users.names
    end
end
