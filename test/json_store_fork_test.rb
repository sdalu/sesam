# frozen_string_literal: true

require "io/wait"

require "fork_support"

# A process forked while another thread is inside a JsonStore
# transaction: the transaction, its writes and its lock are the
# parent's alone, and the child's own calls are any process's.
class JsonStoreForkTest < Minitest::Test
    include ForkSupport

    # The child's write waits for the parent's transaction, and is kept
    # beside what that one kept.
    def test_a_child_s_write_is_kept
        child = nil
        inside { child = forked { committed? } }
        assert_done(child, "its hook did not run")
        assert_equal %w[child parent], names
    end

    def test_an_idle_child_holds_no_lock
        inside { idle }
        assert_predicate self, :free?
    end

    # Its copy of the lock is closed at the fork, not at its next call: a
    # parent killed in its transaction leaves nobody holding it.
    def test_an_idle_child_of_a_parent_killed_holds_no_lock
        read, write = IO.pipe
        parent = forked { inside { write.puts(idle) || sleep } }
        write.close
        child = Integer(read.gets)
        Process.kill(:KILL, parent)
        reaped(parent)
        assert_predicate self, :free?
    ensure
        Process.kill(:KILL, child) if child
        read.close
    end

    def test_the_lock_stays_the_parent_s_meanwhile
        inside do
            assert_done(forked { !@store.in_transaction? })
            idle
            refute_predicate self, :free?, "a fork let go of the lock"
        end
        assert_equal %w[parent], names
    end

    # Process.daemon forks too, its first process gone at once.
    def test_a_daemon_s_write_is_kept
        read, write = IO.pipe
        first = forked { inside { daemon_writes(write) } }
        write.close
        reaped(first)
        assert read.wait_readable(WITHIN), "the daemon's write never ended"
        assert_equal ["true", %w[child]], [read.read, names]
    ensure
        read.close
    end

    private

    def daemon_writes(said)
        Process.daemon(true, true)
        said << Timeout.timeout(WITHIN) { committed? }
    ensure
        exit!
    end

    def committed?
        ran = false
        @store.transaction do
            @store.insert(:users, { name: "child" })
            @store.after_commit { ran = true }
        end
        ran
    end
end

# A process forked by the thread inside the transaction: the parent goes
# on alone, and the child's copy keeps nothing and runs no hook; the
# store is the child's to call once it has left the block.
class JsonStoreForkedInsideTest < Minitest::Test
    include ForkSupport

    def test_the_child_s_copy_keeps_nothing
        ran = []
        child = forking(ran)
        ended { ran.empty? && @store.insert(:users, { name: "b" }).nil? } unless
            child
        assert_done(child)
        assert_equal [%w[b parent], [:commit]], [names, ran]
    end

    def test_a_call_before_the_block_is_left_raises
        @store.transaction do
            assert_done(forked { calls.all? { refused?(it) } })
            @store.insert(:users, { name: "parent" })
        end
        assert_equal %w[parent], names
    end

    private

    # A transaction left by both the parent, given the child's PID, and
    # the child, given nil.
    def forking(ran)
        pid = nil
        @store.transaction do
            @store.insert(:users, { name: "parent" })
            @store.after_commit { ran << :commit }
            @store.after_rollback { ran << :rollback }
            pid = Process.fork
        end
        pid
    end

    def calls
        [-> { @store.first(:users) }, -> { @store.transaction { true } },
         -> { @store.insert(:users, { name: "b" }) },
         -> { @store.after_commit { true } }, -> { @store.rollback! },
         -> { @store.after_rollback { true } }, -> { @store.in_transaction? }]
    end

    def refused?(call)
        call.call
        false
    rescue Sesam::Error => e
        e.message.include?("forked")
    end
end
