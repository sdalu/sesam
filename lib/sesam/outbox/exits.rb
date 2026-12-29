# frozen_string_literal: true

module Sesam
    class Outbox
        # The outboxes this process waits for as it exits: each from its
        # first event until it is closed, whatever else holds it, by one
        # at_exit, asked for at the first. One bound for all of them.
        module Exits
            @open = {}.compare_by_identity
            @lock = Mutex.new

            def self.expect(outbox)
                @lock.synchronize do
                    @open[outbox] = true
                    @asked ||= at_exit { wait } && true
                end
            end

            def self.forget(outbox)
                @lock.synchronize { @open.delete(outbox) }
            end

            def self.wait
                until_at = clock + EXIT_WAIT
                @lock.synchronize { @open.keys }.each do |outbox|
                    outbox.drain(within: [until_at - clock, 0].max)
                end
            end

            def self.clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            private_class_method :clock
        end
        private_constant :Exits
    end
end
