# frozen_string_literal: true

require "securerandom"

module Sesam
    # What follows a request's answer, off its thread (Settings#outbox):
    # a notice after a kept change (sesam_notify), run by WORKERS
    # threads, started at the first event (none for an application
    # that never delivers one). A process forked since starts with
    # none queued and none pending, its own workers at its first
    # event: what the parent queued runs in the parent, once.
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
            @lock = Mutex.new
            @idle = ConditionVariable.new
            emptied
        end

        # `event` (Event, or anything answering kind and call)
        # queued, or dropped where LIMIT are waiting.
        def deliver(event)
            @lock.synchronize do
                forked
                if @pending >= LIMIT
                    warn "sesam: outbox full, #{event.kind} dropped"
                    return
                end
                queued(event)
            end
            nil
        end

        # Every event delivered done: for tests, and for a server
        # shutting down.
        def drain
            @lock.synchronize do
                forked
                @idle.wait(@lock) while @pending.positive?
            end
        end

        private

        # Nothing queued, nothing pending, no worker, in this process.
        def emptied
            @queue = Queue.new
            @pending = 0
            @workers = []
            @pid = Process.pid
        end

        # Emptied in a process forked since: the parent's events, and
        # its workers (dead here), are the parent's.
        def forked
            emptied unless @pid == Process.pid
        end

        # `event` counted pending and queued, for a worker to run.
        def queued(event)
            @pending += 1
            staffed
            @queue << event
        end

        # WORKERS threads alive, each on this process's queue.
        def staffed
            @workers.select!(&:alive?)
            (WORKERS - @workers.size).times do
                @workers << Thread.new(@queue) { work(it) }
            end
        end

        def work(queue)
            loop { run(queue.pop) }
        end

        # An event run, whatever it raised: its slot released, so that
        # drain never waits on it; a signal or an exit still ends the
        # worker (staffed replaces it at the next event), its slot
        # released all the same.
        def run(event)
            event.call
        rescue StandardError, ScriptError => e
            warn "sesam: #{event.kind} failed: #{e.class} " \
                 "(id #{SecureRandom.hex(8)})"
        ensure
            released
        end

        def released
            @lock.synchronize do
                @pending -= 1
                @idle.broadcast if @pending.zero?
            end
        end
    end
end
