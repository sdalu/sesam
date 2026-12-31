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
                while pending > (event ? @asking : 0)
                    left = until_at && (until_at - clock)
                    break if left && left <= 0
                    @idle.wait(@lock, left)
                end
            end

            # The block, given whether this thread is a worker's: an event
            # then counted among those waiting for the others.
            def asking
                own = @lanes.each_value.count { it.worker?(Thread.current) }
                @asking += own
                @idle.broadcast
                yield own.positive?
            ensure
                @asking -= own
            end
        end
    end
end
