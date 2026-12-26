# frozen_string_literal: true

require "delegate"

require "test_helper"

# An invitation is one per user, a key of the store: issuing one
# withdraws the user's others and inserts it in one transaction, and
# an invitation another writer inserted between the two (a Conflict)
# is met by issuing it again, once. Inside a caller's transaction it is
# not retried, the transaction being the caller's to run again.
class InviteRetryTest < Minitest::Test
    # A store on which another invitation for the same user is inserted
    # just before this one, `times` times, as a writer between the
    # delete and the insert would on a database.
    class Raced < SimpleDelegator
        attr_reader :inserts

        def initialize(store, times)
            super(store)
            @times = times
            @inserts = 0
        end

        def insert(table, row)
            if table == :invites
                @inserts += 1
                __getobj__.insert(table, row.merge(digest: "other")) if
                    @inserts <= @times
            end
            __getobj__.insert(table, row)
        end
    end

    def setup
        @store = TestStore.fresh
        Sesam::Users.new(@store).add("alice")
    end

    def test_an_invitation_met_by_another_is_issued_again
        raced = Raced.new(@store, 1)
        token = Sesam::Users.new(raced).invite("alice")
        assert_equal 2, raced.inserts, "not issued again"
        assert_equal "alice", Sesam::Users.new(@store).invitation(token)&.user
        assert_equal 1, @store.count(:invites)
    end

    def test_met_twice_it_is_a_conflict
        raced = Raced.new(@store, 2)
        assert_raises(Sesam::Conflict) do
            Sesam::Users.new(raced).invite("alice")
        end
        assert_equal 2, raced.inserts, "issued more than twice"
    end

    def test_inside_a_transaction_it_is_not_retried
        raced = Raced.new(@store, 1)
        assert_raises(Sesam::Conflict) do
            raced.transaction { Sesam::Users.new(raced).invite("alice") }
        end
        assert_equal 1, raced.inserts, "retried in the caller's transaction"
    end
end
