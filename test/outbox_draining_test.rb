# frozen_string_literal: true

require "test_helper"

# Two events of an outbox waiting for it to be empty, at once: each
# waits for the others, never for one that waits too.
class OutboxDrainingTest < Minitest::Test
    def setup
        @outbox = Sesam::Outbox.new
        @met = Queue.new
        @done = Queue.new
        2.times { @outbox.deliver(draining) }
    end

    def test_two_events_draining_at_once_do_not_wait_for_each_other
        assert_equal [true, true], Array.new(2) { @done.pop(timeout: 3) }
    end

    # What is queued meanwhile has a worker to run it, both of the
    # lane's being taken by those that wait.
    def test_what_is_queued_while_they_wait_is_run
        3.times do
            @outbox.deliver(Sesam::Outbox::Event.new(kind: :notify,
                                                     work: -> { @done << 1 }))
        end
        assert_equal 5, Array.new(5) { @done.pop(timeout: 3) }.compact.size
    end

    # Who is no event waits for both, those that wait too.
    def test_one_outside_waits_for_them
        @outbox.drain(within: 5)
        assert_equal 2, @done.size
    end

    private

    # An event draining the outbox once another does.
    def draining
        work = lambda do
            @met << true
            sleep 0.01 until @met.size == 2
            @outbox.drain
            sleep 0.05
            @done << true
        end
        Sesam::Outbox::Event.new(kind: :notify, work:)
    end
end
