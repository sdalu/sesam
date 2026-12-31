# frozen_string_literal: true

module Sesam
    class Outbox
        # A queue of the outbox's, bounded by LIMIT, and the WORKERS
        # threads running it, started at its first event. Its counts
        # are read and moved under the outbox's lock alone.
        class Lane
            # What a worker's thread is called.
            NAME = "sesam outbox"

            attr_reader :pending, :asking

            # The workers hand each event they pop to `run` (the
            # outbox's), with this lane.
            def initialize(&run)
                @run = run
                @queue = Queue.new
                @pending = 0
                @asking = 0
                @workers = []
                @closed = false
            end

            def full? = @pending >= LIMIT

            # `event` counted pending and queued, for a worker to run;
            # ThreadError, neither done, where there is none to.
            def queued(event)
                staffed
                @pending += 1
                @queue << event
            end

            # Whether `thread` is a worker of this lane's.
            def worker?(thread) = @workers.include?(thread)

            # `count` more workers, each running an event that waits for
            # the others (Draining): as many more take their place
            # meanwhile, or what is queued would have none to run it. Kept
            # after, for the next that ask.
            def asked(count)
                @asking += count
                staffed if count.positive? && !@closed
            end

            # One event done: its slot free.
            def released = @pending -= 1

            # The worker `thread` ending, whatever its event raised: another
            # in its place where events wait, which no other might run
            # before the next is delivered. None where the system gives no
            # thread, as at the process's exit: the next event asks again.
            def left(thread)
                @workers.delete(thread)
                staffed if @pending.positive? && !@closed
            rescue ThreadError
                nil
            end

            # Closed: what waits dropped (how many), no worker made any
            # more, each ending once it asks for another event, though
            # what should have ended it was lost to an ensure raising;
            # the workers, for the outbox to end.
            def closed
                @closed = true
                dropped = @queue.size
                @queue.clear
                @queue.close
                @pending -= dropped
                [dropped, @workers.dup]
            end

            private

            # WORKERS threads alive (and one for each asking), each on this
            # lane's queue, or as many
            # as the system gives (the process's limit), one at the least;
            # ThreadError for none. The next event asks for the others.
            def staffed
                @workers.select!(&:alive?)
                refused = nil
                (WORKERS + @asking - @workers.size).times do
                    @workers << Thread.new(@queue) { work(it) }
                                      .tap { it.name = NAME }
                rescue ThreadError => e
                    refused = e
                end
                raise refused if refused && @workers.empty?
            end

            def work(queue)
                while (event = queue.pop)
                    @run.call(self, event)
                end
            end
        end
    end
end
