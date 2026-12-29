# frozen_string_literal: true

require "tmpdir"

require "test_helper"
require "sesam/sequel"

# A SequelStore's hooks and the connection: once a transaction of the
# store's has ended they run with it given back, so that one may wait
# for another thread though the pool has no second connection; and a
# savepoint rolled back runs its own at once, all of them, their
# failure raised once the transaction ends.
class SequelStoreHooksTest < Minitest::Test
    def setup
        @dir = Dir.mktmpdir("sesam-hooks")
        @db = Sequel.sqlite(File.join(@dir, "users.db"),
                            max_connections: 1, pool_timeout: 1)
        Sesam.migrate(@db)
        @store = Sesam::SequelStore.new(@db)
        @users = Sesam::Users.new(@store)
    end

    def teardown
        @db.disconnect
        FileUtils.remove_entry(@dir)
    end

    def test_one_connection_serves_a_hook_s_other_thread
        seen = []
        read = -> { seen << Thread.new { @users.names }.value }
        @store.transaction { @store.after_commit(&read) && @users.add("alice") }
        @store.transaction do
            @store.after_rollback(&read)
            @users.add("bob")
            @store.rollback!
        end
        assert_equal [["alice"], ["alice"]], seen
    end

    def test_a_savepoint_s_hooks_run_as_it_rolls_back
        ran = []
        error = assert_raises(RuntimeError) do
            @store.transaction do
                undone_savepoint(ran)
                ran << :going_on
                @users.add("alice")
            end
        end
        assert_equal ["first", %i[second going_on], ["alice"]],
                     [error.message, ran, @users.names]
    end

    # Sequel's own to run, in its order, in a transaction it opened.
    def test_in_the_application_s_own_transaction_they_are_sequel_s
        ran = []
        @db.transaction do
            @store.after_commit { ran << :store }
            @db.after_commit { ran << :direct }
        end
        assert_equal %i[store direct], ran
    end

    private

    def undone_savepoint(ran)
        @db.transaction(savepoint: true) do
            @store.after_rollback { raise "first" }
            @store.after_rollback { ran << :second }
            @store.after_commit { ran << :never }
            raise Sequel::Rollback
        end
    end
end
