# frozen_string_literal: true

require "weakref"

require "test_helper"

# An outbox closed: what it was given is done, within a bound, its
# workers gone, and nothing of the process holding it any more; an
# application replacing its settings closes the one it leaves.
class OutboxCloseTest < Minitest::Test
    KINDS = %i[notify recover].freeze

    def test_five_closed_twice_leave_no_worker_and_are_collected
        before = workers
        ran = Queue.new
        refs = Array.new(5) { closed(ran) }
        assert_equal 10, ran.size
        assert_empty workers - before
        3.times { GC.start }
        assert_operator refs.count(&:weakref_alive?), :<, 5,
                        "every closed outbox is still held"
    end

    def test_what_waits_is_done_first
        outbox = Sesam::Outbox.new
        ran = []
        5.times { |n| outbox.deliver(event { ran << n }) }
        outbox.close
        assert_equal 5, ran.size
    end

    # Past the bound: what runs is ended as at the process's exit, its
    # ensure run, and what waits is dropped, said by its number.
    def test_past_its_bound_what_is_left_is_ended
        outbox = Sesam::Outbox.new
        ended = Queue.new
        stuck = Array.new(2) { event { hang(ended) } }
        _, said = capture_io do
            (stuck + Array.new(3) { event { nil } }).each { outbox.deliver(it) }
            outbox.close(within: 0.2)
        end
        assert_equal 2, ended.size
        assert_match(/sesam: outbox closed, 3 dropped/, said)
    end

    # An ensure raising takes the place of what ends its worker.
    def test_an_ensure_that_raises_leaves_no_worker
        before = workers
        outbox = Sesam::Outbox.new
        started = Queue.new
        outbox.deliver(event { broken(started) })
        started.pop
        capture_io { outbox.close(within: 0.1) }
        assert_empty workers - before
    end

    def test_an_event_closing_its_own_outbox_leaves_no_worker
        before = workers
        outbox = Sesam::Outbox.new
        outbox.deliver(event { outbox.close(within: 0.1) })
        outbox.drain(within: 5)
        (workers - before).each { it.join(2) }
        assert_empty workers - before
    end

    # It waits for the others, not for itself: with no bound too.
    def test_an_event_closing_its_own_outbox_waits_for_the_others_alone
        outbox = Sesam::Outbox.new
        done = Queue.new
        outbox.deliver(event { sleep 0.1 and done << :other })
        outbox.deliver(event { outbox.close(within: nil) or done << :closed })
        assert_equal %i[other closed], Array.new(2) { done.pop(timeout: 5) }
    end

    # Those whose ensure goes on are waited for together, as long again
    # as the bound, not each in its turn.
    def test_ensures_that_go_on_are_waited_for_once
        outbox = Sesam::Outbox.new
        go, started = Array.new(2) { Queue.new }
        2.times { outbox.deliver(event { stuck(go, started) }) }
        2.times { started.pop }
        assert_in_delta 0.6, seconds { outbox.close(within: 0.3) }, 0.5
    ensure
        go.close
    end

    def test_an_event_delivered_after_is_dropped_and_said
        outbox = Sesam::Outbox.new
        outbox.close
        ran = []
        _, said = capture_io { outbox.deliver(event { ran << 1 }) }
        outbox.drain(within: 1)
        assert_equal ["sesam: outbox closed, notify dropped\n", []], [said, ran]
    end

    private

    # An outbox that ran an event in each lane, closed twice.
    def closed(ran)
        outbox = Sesam::Outbox.new
        KINDS.each { |kind| outbox.deliver(event(kind) { ran << kind }) }
        2.times { outbox.close }
        WeakRef.new(outbox)
    end

    def hang(ended)
        sleep
    ensure
        ended << true
    end

    # What `hang` is, its ensure waiting for `go`, or raising.
    def stuck(go, started)
        started << true
        sleep
    ensure
        go.pop
    end

    def broken(started)
        started << true
        sleep
    ensure
        raise "the store is down"
    end

    def seconds
        from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        yield
        Process.clock_gettime(Process::CLOCK_MONOTONIC) - from
    end

    # The threads running an outbox's lanes.
    def workers
        Thread.list.select { it.name == Sesam::Outbox::Lane::NAME }
    end

    def event(kind = :notify, &work) = Sesam::Outbox::Event.new(kind, work)
end
