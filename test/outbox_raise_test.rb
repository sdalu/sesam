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

    private

    def event(kind, &work) = Sesam::Outbox::Event.new(kind, work)
end
