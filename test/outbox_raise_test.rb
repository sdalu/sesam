# frozen_string_literal: true

require "test_helper"
require "timeout"

# An event raising what is not a StandardError (a stub left as
# NotImplementedError, a ScriptError) is said as any failure, its worker
# goes on, and drain returns: no slot is kept by it.
class OutboxRaiseTest < Minitest::Test
    def test_a_script_error_neither_kills_a_worker_nor_hangs_drain
        outbox = Sesam::Outbox.new
        ran = []
        _, said = capture_io do
            outbox.deliver(event(:stub) { raise NotImplementedError })
            outbox.deliver(event(:next) { ran << :next })
            Timeout.timeout(3) { outbox.drain }
        end
        assert_equal [:next], ran
        assert_match(/sesam: stub failed: NotImplementedError \(id \h{16}\)/,
                     said)
    end

    # A worker such an exception ends is replaced at once where events
    # wait, not at the next one delivered.
    def test_what_waits_runs_though_every_worker_dies
        go, ran = Array.new(2) { Queue.new }
        ending = Array.new(Sesam::Outbox::WORKERS) { event(:end) { die(go) } }
        waiting = Array.new(3) { event(:next) { ran << true } }
        quiet { delivered(ending + waiting) { ending.each { go << true } } }
        assert_equal 3, ran.size
    end

    # Thread.exit runs its ensures as a killed thread does.
    def test_what_waits_runs_though_every_worker_exits
        go, ran = Array.new(2) { Queue.new }
        ending = Array.new(Sesam::Outbox::WORKERS) do
            event(:end) { go.pop && Thread.exit }
        end
        waiting = Array.new(3) { event(:next) { ran << true } }
        delivered(ending + waiting) { ending.each { go << true } }
        assert_equal 3, ran.size
    end

    private

    # `events` delivered, the block run, and what waits given its time.
    def delivered(events)
        outbox = Sesam::Outbox.new
        events.each { outbox.deliver(it) }
        yield
        outbox.drain(within: 3)
    end

    # An end of its thread that is no failure of an event's.
    def die(go)
        go.pop
        raise NoMemoryError, "at the event's own"
    end

    def quiet
        was = Thread.report_on_exception
        Thread.report_on_exception = false
        yield
    ensure
        Thread.report_on_exception = was
    end

    def event(kind, &work) = Sesam::Outbox::Event.new(kind, work)
end
