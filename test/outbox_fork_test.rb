# frozen_string_literal: true

require "test_helper"

# An Outbox in a process forked from one with events queued: the
# child starts with none queued and none pending, so its drain returns
# at once and it runs only what it delivers itself; what the parent
# queued runs in the parent, once.
class OutboxForkTest < Minitest::Test
    def setup
        @outbox = Sesam::Outbox.new
        @read, @write = IO.pipe
        @gate = Queue.new
    end

    def teardown
        [@read, @write].each { it.close unless it.closed? }
    end

    def test_the_child_starts_empty_and_the_parent_runs_its_own
        both_workers_held
        @outbox.deliver(said(:queued))
        child = fork { in_child }
        Process.wait(child)
        Sesam::Outbox::WORKERS.times { @gate << true }
        @outbox.drain
        @write.close
        assert_equal ran_expected(child), @read.read.lines.map(&:chomp).sort
    end

    private

    def ran_expected(child)
        ["child #{child} drained: true",
         "child #{child} ran child",
         "#{Process.pid} ran held", "#{Process.pid} ran held",
         "#{Process.pid} ran queued"].sort
    end

    # Each worker of the parent's busy with an event that waits for
    # the gate, so that the next one delivered stays queued.
    def both_workers_held
        started = Queue.new
        Sesam::Outbox::WORKERS.times do
            @outbox.deliver(event(:held) do
                started << true
                @gate.pop
                @write.puts "#{Process.pid} ran held"
            end)
        end
        Sesam::Outbox::WORKERS.times { started.pop }
    end

    # The child delivers an event of its own, then says whether its
    # drain returned within a second.
    def in_child
        mine = event(:child) { @write.puts "child #{Process.pid} ran child" }
        @outbox.deliver(mine)
        drained = !Thread.new { @outbox.drain }.join(1).nil?
        @write.puts "child #{Process.pid} drained: #{drained}"
        @write.flush
        exit!(0)
    end

    def said(kind) = event(kind) { @write.puts "#{Process.pid} ran #{kind}" }

    def event(kind, &work) = Sesam::Outbox::Event.new(kind:, work:)
end
