# frozen_string_literal: true

require "test_helper"

# A lane holds a hundred events, those its workers run among them: both
# held, ninety-eight more wait, and the next are dropped, each said.
class OutboxCapacityTest < Minitest::Test
    def test_what_runs_is_among_the_hundred
        outbox = Sesam::Outbox.new
        go = held(outbox, Sesam::Outbox::WORKERS)
        ran = Queue.new
        _, said = capture_io do
            100.times { outbox.deliver(event { ran << true }) }
        end
        go.close
        outbox.drain(within: 5)
        assert_equal [98, 2], [ran.size, said.scan("notify dropped").size]
    end

    private

    # `count` workers of `outbox` held until the queue answered closes.
    def held(outbox, count)
        go, started = Array.new(2) { Queue.new }
        count.times { outbox.deliver(event { (started << true) && go.pop }) }
        count.times { started.pop }
        go
    end

    def event(&work) = Sesam::Outbox::Event.new(kind: :notify, work:)
end
