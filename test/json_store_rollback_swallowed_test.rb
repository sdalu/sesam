# frozen_string_literal: true

require "json_store_support"

# A rollback! the application swallows, rescuing any StandardError
# around it: JsonStore's transactions keep nothing all the same and
# answer nil, as SequelStore's do (rollback_swallowed_test.rb), and
# what waited for the commit does not run.
class JsonStoreRollbackSwallowedTest < Minitest::Test
    include JsonStoreSupport

    def test_the_transaction_keeps_nothing_and_answers_nil
        ran = []
        got = @store.transaction do
            @store.after_commit { ran << :kept }
            @store.after_rollback { ran << :undone }
            @store.insert(:users, { name: "alice" })
            undone
            @store.insert(:users, { name: "bob" })
            :done
        end
        assert_equal [nil, 0, [:undone]], [got, @store.count(:users), ran]
    end

    def test_each_one_ending_after_it_answers_nil
        nested = nil
        @store.transaction do
            @store.transaction { undone }
            nested = @store.transaction { :nested }
        end
        assert_nil nested
    end

    # The block goes on, and reads what it would have.
    def test_what_is_read_after_it_is_what_is_there
        @store.insert(:users, { name: "alice" })
        got = nil
        @store.transaction do
            undone
            got = [@store.first(:users, name: "alice")&.fetch(:name),
                   @store.locked(:users, name: "bob"),
                   @store.count(:users), @store.all(:users).size]
        end
        assert_equal ["alice", nil, 1, 1], got
    end

    # The next transaction is its own, a hook's of this one too, whose
    # rollback is not this one's.
    def test_the_next_is_kept
        @store.transaction { undone }
        got = @store.transaction do
            @store.after_commit { @store.transaction { undone } }
            @store.insert(:users, { name: "alice" })
            :kept
        end
        assert_equal [:kept, 1], [got, @store.count(:users)]
    end

    def test_an_invitation_is_not_issued
        users = Sesam::Users.new(@store)
        users.add("alice")
        assert_nil(users.invite("alice") { undone })
        assert_equal 0, @store.count(:invites)
    end

    private

    def undone
        @store.rollback!
    rescue StandardError
        :logged
    end
end
