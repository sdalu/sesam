# frozen_string_literal: true

require "timeout"

require "json_store_support"

# Processes forked by a test beside a transaction open in another
# thread (JsonStoreSupport's store). A child ends by exit!, its status
# saying whether its block was true, and is waited for by its PID,
# WITHIN seconds at most; one left is killed.
module ForkSupport
    include JsonStoreSupport

    WITHIN = 10

    def setup
        super
        @pids = []
    end

    def teardown
        @pids.dup.each do |pid|
            Process.kill(:KILL, pid)
            reaped(pid)
        end
        super
    end

    # The PID of a child running the block.
    def forked(&) = Process.fork { ended(&) }.tap { @pids << it }

    # This process, a child, ended: 0 where the block is true, 1 where it
    # is not, 2 where it raises.
    def ended
        exit!(yield ? 0 : 1)
    rescue Exception => e # rubocop:disable Lint/RescueException
        warn "in the child: #{e.class}: #{e.message}"
        exit!(2)
    end

    # The status of the child `pid`, ended.
    def reaped(pid)
        Timeout.timeout(WITHIN) { Process.wait2(pid).last }
               .tap { @pids.delete(pid) }
    end

    def assert_done(pid, message = nil)
        assert_equal 0, reaped(pid).exitstatus, message
    end

    # The PID of a child that does nothing, once it runs.
    def idle
        read, write = IO.pipe
        pid = forked do
            write << "x"
            write.close
            sleep
        end
        write.close
        read.read(1)
        read.close
        pid
    end

    # The block run while another thread is inside a transaction that
    # wrote "parent", which then ends.
    def inside
        entered, go = Array.new(2) { Queue.new }
        thread = Thread.new { parent_writes(entered, go) }
        assert entered.pop(timeout: WITHIN), "no transaction was entered"
        yield
    ensure
        go << true
        thread.join
    end

    def parent_writes(entered, go)
        @store.transaction do
            @store.insert(:users, { name: "parent" })
            entered << true
            go.pop
        end
    end

    # Whether another process can take the lock now.
    def free?
        taking = forked do
            File.open("#{@path}.lock") do |lock|
                lock.flock(File::LOCK_EX | File::LOCK_NB)
            end
        end
        reaped(taking).success?
    end

    # The users kept, a lock never let go of being a failure, no hang.
    def names
        Timeout.timeout(WITHIN) { @store.all(:users, order: [:name]) }
               .map { it[:name] }
    end
end
