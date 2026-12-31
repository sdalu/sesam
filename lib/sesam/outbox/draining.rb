# frozen_string_literal: true

module Sesam
    class Outbox
        # An outbox waited for until it is empty (Outbox).
        module Draining
            # Every event delivered done, or `within` seconds passed where
            # given: for tests, and for a server shutting down. An event
            # asking it waits for the others alone, but those asking it
            # too.
            def drain(within: nil)
                until_at = within && (clock + within)
                @lock.synchronize do
                    forked
                    asking { |event| waited(until_at, event) }
                end
            end

            private

            # Until none is pending, or for an `event` asking, none but
            # those asking.
            def waited(until_at, event)
                while pending > (event ? asking_in_all : 0)
                    left = until_at && (until_at - clock)
                    break if left && left <= 0
                    @idle.wait(@lock, left)
                end
            end

            def asking_in_all = @lanes.each_value.sum(&:asking)

            # The block, given whether this thread is a worker's: an event
            # then counted among those waiting for the others (Lane#asked).
            def asking
                own = @lanes.each_value.find { it.worker?(Thread.current) }
                own&.asked(1)
                @idle.broadcast
                yield !own.nil?
            ensure
                own&.asked(-1)
            end
        end
    end
end
