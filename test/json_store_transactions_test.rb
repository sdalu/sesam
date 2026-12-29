# frozen_string_literal: true

require "json_store_support"

# JsonStore's transactions: all or nothing, joined when nested, and
# serialised across processes.
class JsonStoreTransactionsTest < Minitest::Test
    include JsonStoreSupport

    def test_exception_leaves_the_file_byte_identical
        @store.insert(:users, { name: "a" })
        before = File.binread(@path)
        assert_raises(RuntimeError) do
            @store.transaction do
                @store.insert(:users, { name: "b" })
                raise "boom"
            end
        end
        assert_equal before, File.binread(@path)
        assert_equal 1, @store.count(:users)
    end

    def test_rollback_keeps_nothing_and_returns_nil
        @store.insert(:users, { name: "a" })
        result = @store.transaction do
            @store.insert(:users, { name: "b" })
            @store.rollback!
        end
        assert_nil result
        assert_equal 1, @store.count(:users)
    end

    def test_transaction_returns_the_blocks_value
        assert_equal(42, @store.transaction { 42 })
    end

    def test_rollback_outside_a_transaction_raises
        assert_raises(Sesam::Error) { @store.rollback! }
    end

    def test_a_transaction_is_said_open_inside_only
        refute @store.in_transaction?
        assert(@store.transaction { @store.in_transaction? })
        refute @store.in_transaction?
    end

    # The inner transaction joins the outer: its write goes with it.
    def test_nested_transaction_joins_the_outer
        assert_raises(RuntimeError) do
            @store.transaction do
                @store.transaction { @store.insert(:users, { name: "in" }) }
                raise "boom"
            end
        end
        assert_equal 0, @store.count(:users)
    end

    # No savepoint: a rollback in the inner one undoes the outermost
    # whole, the outer's own earlier write included, and it returns nil.
    def test_rollback_in_a_nested_transaction_undoes_the_outermost
        result = @store.transaction do
            @store.insert(:users, { name: "outer" })
            @store.transaction do
                @store.insert(:users, { name: "inner" })
                @store.rollback!
            end
            :not_reached
        end
        assert_nil result
        assert_equal 0, @store.count(:users)
    end

    # Two processes, each with its own store, share one path.
    def test_two_processes_insert_at_once
        pids = Array.new(2) { fork_inserting(25) }
        codes = pids.map { Process.wait2(it).last.exitstatus }
        assert_equal [0, 0], codes
        keys = Sesam::JsonStore.new(@path).all(:user_keys)
        assert_equal 50, keys.size
        assert_equal 50, keys.map { it[:id] }.uniq.size
    end

    # A block left early keeps its writes, as one that ends does.
    def test_a_break_out_of_the_block_keeps_its_writes
        ran = []
        @store.transaction do
            @store.insert(:users, { name: "a" })
            @store.after_commit { ran << :commit }
            break
        end
        assert_equal [1, [:commit]], [@store.count(:users), ran]
    end

    private

    def fork_inserting(count)
        Process.fork do
            store = Sesam::JsonStore.new(@path)
            count.times { store.insert(:user_keys, { user: "a" }) }
            exit!(0)
        rescue Exception # rubocop:disable Lint/RescueException
            exit!(1)
        end
    end
end

# A transaction whose thread is killed (Thread#kill, which runs ensure
# but no rescue) keeps none of its writes and runs its rollback hooks,
# on the store SESAM_STORE names: Sequel rolls such a one back.
class KilledTransactionTest < Minitest::Test
    def setup = @store = TestStore::KIND == "json" ? TestStore.json : sequel

    def teardown = @db&.disconnect

    def test_a_killed_transaction_keeps_nothing_and_rolls_back
        ran = []
        killed(ran)
        assert_equal [0, [:rollback]], [@store.count(:users), ran]
    end

    private

    # One connection to SQLite in memory: a second one, which the
    # thread would be given, opens a database of its own, empty.
    def sequel
        @db = Sequel.sqlite(max_connections: 1)
        Sesam.migrate(@db)
        Sesam::SequelStore.new(@db)
    end

    # A thread killed after its transaction's first write, while it
    # waits before a second one.
    def killed(ran)
        reached = Queue.new
        thread = Thread.new { writing(ran, reached) }
        assert reached.pop(timeout: 10), "the transaction never wrote"
        thread.kill
        thread.join
    end

    def writing(ran, reached)
        @store.transaction do
            @store.insert(:users, { name: "a", created_at: 0 })
            @store.after_commit { ran << :commit }
            @store.after_rollback { ran << :rollback }
            reached << true
            sleep
        end
    end
end
