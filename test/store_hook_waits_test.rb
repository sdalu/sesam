# frozen_string_literal: true

require "timeout"

require "test_helper"

# A block run once a transaction is kept, or once it is rolled back, may
# wait for another thread that calls the store: the store is let go of
# by then, on JsonStore as on a database.
class StoreHookWaitsTest < Minitest::Test
    def setup
        @store = store
        @users = Sesam::Users.new(@store)
    end

    def test_after_a_commit_another_thread_reads_what_was_kept
        seen = nil
        within_seconds do
            @store.transaction do
                @users.add("alice")
                @store.after_commit { seen = elsewhere { count } }
            end
        end
        assert_equal 1, seen
    end

    def test_after_a_rollback_another_thread_writes
        within_seconds do
            @store.transaction do
                @store.after_rollback { elsewhere { @users.add("bob") } }
                @users.add("alice")
                @store.rollback!
            end
        end
        assert_equal ["bob"], @users.names
    end

    # What a hook's own thread keeps meanwhile is no matter of the
    # transaction's answer.
    def test_the_answer_is_the_transaction_s_own
        got = within_seconds do
            @store.transaction do
                @store.after_commit do
                    elsewhere { @store.transaction { @store.rollback! } }
                end
                @users.add("alice")
                :kept
            end
        end
        assert_equal :kept, got
    end

    private

    # A database in memory has one connection, held by the thread whose
    # hook runs: one in a file, as an application's.
    def store
        return TestStore.fresh if TestStore::KIND == "json"
        dir = Dir.mktmpdir("sesam-hook")
        Minitest.after_run { FileUtils.rm_rf(dir) }
        db = Sequel.sqlite(File.join(dir, "users.db"))
        Sesam.migrate(db)
        Sesam::SequelStore.new(db)
    end

    def count = @store.count(:users)
    def elsewhere(&) = Thread.new(&).value
    def within_seconds(&) = Timeout.timeout(5, &)
end
