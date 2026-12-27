# frozen_string_literal: true

module Sesam
    class Outbox
        # A queue of the outbox's, bounded by LIMIT, and the WORKERS
        # threads running it, started at its first event. Its counts
        # are read and moved under the outbox's lock alone.
        class Lane
            attr_reader :pending

            # The workers hand each event they pop to `run` (the
            # outbox's), with this lane.
            def initialize(&run)
                @run = run
                @queue = Queue.new
                @pending = 0
                @workers = []
            end

            def full? = @pending >= LIMIT

            # `event` counted pending and queued, for a worker to run.
            def queued(event)
                @pending += 1
                staffed
                @queue << event
            end

            # One event done: its slot free.
            def released = @pending -= 1

            private

            # WORKERS threads alive, each on this lane's queue.
            def staffed
                @workers.select!(&:alive?)
                (WORKERS - @workers.size).times do
                    @workers << Thread.new(@queue) { work(it) }
                end
            end

            def work(queue)
                loop { @run.call(self, queue.pop) }
            end
        end
    end
end
