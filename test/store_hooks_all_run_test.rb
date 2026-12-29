# frozen_string_literal: true

require "test_helper"

# The blocks waiting for a transaction's end all run, though one of
# them raises: what a change gives beyond the store (a cookie, a
# notice) is not lost to a hook of the application's asked before it.
# The first failure is raised once they have, the transaction's outcome
# as it was.
class StoreHooksAllRunTest < Minitest::Test
    class Broken < StandardError; end

    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        @ran = []
    end

    def test_after_a_commit
        error = assert_raises(Broken) { ended(:after_commit) }
        assert_equal ["first", %i[second third], ["alice"]],
                     [error.message, @ran, @users.names]
    end

    def test_after_a_rollback
        error = assert_raises(Broken) do
            ended(:after_rollback) { @store.rollback! }
        end
        assert_equal ["first", %i[second third], []],
                     [error.message, @ran, @users.names]
    end

    # What rolled it back is the failure's cause.
    def test_after_an_exception
        error = assert_raises(Broken) do
            ended(:after_rollback) { raise ArgumentError, "why" }
        end
        assert_equal ["why", %i[second third]], [error.cause&.message, @ran]
    end

    def test_a_change_s_notice_is_told_all_the_same
        told = []
        assert_raises(Broken) do
            @store.transaction do
                @store.after_commit { raise Broken, "the application's" }
                @store.after_commit { told << :notice }
                @store.transaction { @users.add("alice") }
            end
        end
        assert_equal [:notice], told
    end

    private

    # A transaction adding alice, three blocks waiting for its end
    # (`hook`), the first and the last raising.
    def ended(hook)
        @store.transaction do
            @store.public_send(hook) { raise Broken, "first" }
            @store.public_send(hook) { @ran << :second }
            @store.public_send(hook) { (@ran << :third) && raise("last") }
            @users.add("alice")
            yield if block_given?
        end
    end
end
