# frozen_string_literal: true

require "securerandom"

module Sesam
    module Web
        # What follows a request's answer, off its thread (Settings#outbox):
        # a notice after a kept change (sesam_notify), run by WORKERS
        # threads, started at the first event (none for an application
        # that never delivers one, and again in a process forked since).
        # At most LIMIT events wait: one more is dropped, said on the
        # server's output by its kind alone, so that a flood of requests
        # makes no unbounded queue. A failure there is said by its class
        # and a random id to find it by, never its message, which may
        # hold an address or a link: the request was answered already,
        # and a change kept is never answered as failed.
        class Outbox
            WORKERS = 2
            LIMIT = 100

            # Work for the workers: what it is (`kind`, a Symbol, all that
            # is said of it), and the callable doing it.
            Event = Data.define(:kind, :work) do
                def call = work.call
            end

            def initialize
                @queue = Queue.new
                @lock = Mutex.new
                @idle = ConditionVariable.new
                @pending = 0
                @workers = []
            end

            # `event` (Event, or anything answering kind and call)
            # queued, or dropped where LIMIT are waiting.
            def deliver(event)
                @lock.synchronize do
                    if @pending >= LIMIT
                        warn "sesam: outbox full, #{event.kind} dropped"
                        return
                    end
                    @pending += 1
                    staffed
                end
                @queue << event
                nil
            end

            # Every event delivered done: for tests, and for a server
            # shutting down.
            def drain
                @lock.synchronize do
                    @idle.wait(@lock) while @pending.positive?
                end
            end

            private

            # WORKERS threads alive, a thread of a parent process (dead in
            # a fork) replaced.
            def staffed
                @workers.select!(&:alive?)
                (WORKERS - @workers.size).times do
                    @workers << Thread.new { work }
                end
            end

            def work
                loop do
                    event = @queue.pop
                    run(event)
                    @lock.synchronize do
                        @pending -= 1
                        @idle.broadcast if @pending.zero?
                    end
                end
            end

            def run(event)
                event.call
            rescue StandardError => e
                warn "sesam: #{event.kind} failed: #{e.class} " \
                     "(id #{SecureRandom.hex(8)})"
            end
        end
    end
end
