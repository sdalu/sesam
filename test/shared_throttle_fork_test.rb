# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "shared_throttle_support"

# Processes counting at once on one file let the limit through, and no
# more.
class SharedThrottleForkTest < Minitest::Test
    include SharedThrottleSupport

    LIMIT = 20

    # A server loading its application, then forking its workers: one
    # object, in each of them.
    def test_one_made_before_the_fork
        throttle = shared
        throttle.failed!("k")
        assert_equal(LIMIT - 1, let_through { throttle })
    end

    def test_one_made_in_each_process
        assert_equal(LIMIT, let_through { shared })
    end

    # A fork while another thread counts leaves the child a throttle
    # it can use.
    def test_forked_while_a_thread_counts
        throttle = shared
        counting = Thread.new { loop { throttle.failed!("busy") } }
        5.times do
            assert_done(forked { throttle.blocked?("none", 1) == false })
        end
    ensure
        counting&.kill&.join
    end

    # Forked as another thread has counted in memory and not yet in the
    # file, where the write then fails: the child counts by the file.
    def test_forked_while_a_thread_has_yet_to_write
        throttle = shared
        counted, go = Array.new(2) { Queue.new }
        thread = Thread.new { stopped(throttle, counted, go) }
        counted.pop(timeout: WITHIN)
        child = forked { throttle.blocked?("k", 1) == false }
        go << true
        thread.join
        assert_done(child)
    end

    # A child holding its parent's open file would hold the lock with
    # it, were the parent killed before letting go.
    def test_a_parent_killed_as_it_counts_leaves_no_lock
        shared
        read, write = IO.pipe
        parent = forked { killed_counting(write) }
        write.close
        child = Integer(read.gets)
        reaped(parent)
        Timeout.timeout(WITHIN) { refute shared.blocked?("k", 1) }
    ensure
        Process.kill(:KILL, child) if child
    end

    private

    # This process killed as a thread of its writes, a child forked
    # meanwhile, whose PID is written first.
    def killed_counting(write)
        throttle = shared
        counted, go = Array.new(2) { Queue.new }
        Thread.new { stopped(throttle, counted, go) }
        counted.pop(timeout: WITHIN)
        child = Process.fork { sleep(2 * WITHIN) }
        write.puts(child)
        Process.kill(:KILL, Process.pid)
        sleep
    end

    # A failure counted, its write waiting for `go`, then failing.
    def stopped(throttle, counted, go)
        full = lambda do |_|
            counted << true
            go.pop
            raise Errno::ENOSPC
        end
        journal = throttle.instance_variable_get(:@journal)
        journal.stub(:add, full) { throttle.failed!("k") }
    rescue Errno::ENOSPC
        nil
    end

    # How many tries of 4 processes at once, 3 threads each, were let
    # through, each process counting by the block's throttle.
    def let_through
        read, write = IO.pipe
        pids = Array.new(4) do
            forked { tries(yield) { write.syswrite("x") } }
        end
        write.close
        pids.each { assert_done(it) }
        read.read.size
    end

    def tries(throttle)
        Array.new(3) do
            Thread.new do
                10.times { yield unless throttle.attempt!("k", LIMIT) }
            end
        end.each(&:join)
    end
end
