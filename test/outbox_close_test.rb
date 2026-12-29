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

    # The threads running an outbox's lanes.
    def workers
        Thread.list.select { it.name == Sesam::Outbox::Lane::NAME }
    end

    def event(kind = :notify, &work) = Sesam::Outbox::Event.new(kind, work)
end
