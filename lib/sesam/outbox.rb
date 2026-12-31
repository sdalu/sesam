# frozen_string_literal: true

require "timeout"

require "sesam/outbox/exits"
require "sesam/outbox/lane"

module Sesam
    # What follows a request's answer, off its thread (Settings#outbox):
    # a notice after a kept change (the notify hook), a recovery ask
    # (kind :recover), and a session said seen (:seen), each kind of
    # APART in a lane of its own and every other kind in the main one
    # (Lane), so that a burst of either neither fills the notices' bound
    # nor holds their workers.
    # Each lane is run by WORKERS threads, started at its first event
    # (none for an application that never delivers one). A process
    # forked since starts with none queued and none pending, its own
    # workers at its first event: what the parent queued runs in the
    # parent, once. At most LIMIT events are in a lane, those its
    # workers run among them: one more is dropped, said on the server's
    # output by its kind alone, so that a flood of requests makes no
    # unbounded queue. An event running past `timeout` seconds is ended
    # (Timeout::Error), its slot released for the next. A failure there
    # is said by its class and a random id to find it by, never its
    # message, which may hold an address or a link: the request was
    # answered already, and a change kept is never answered as failed;
    # so is one no thread could be started for (the process at its
    # limit). At exit, the process waits EXIT_WAIT seconds at most for
    # what is queued (Exits). Its workers wait for the next event for as
    # long as the process runs: one an application replaces, with the
    # settings holding it, is closed (#close).
    class Outbox
        WORKERS = 2
        LIMIT = 100
        TIMEOUT = 30
        EXIT_WAIT = 5
        APART = %i[recover seen].freeze

        # Work for the workers: what it is (`kind`, a Symbol, all that
        # is said of it), and the callable doing it.
        Event = Data.define(:kind, :work) do
            def call = work.call
        end

        attr_reader :timeout

        def initialize(timeout: TIMEOUT)
            @timeout = timeout
            @lock = Mutex.new
            @idle = ConditionVariable.new
            @closed = false
            emptied
        end

        # `event` (Event, or anything answering kind and call)
        # queued in its lane, or dropped where LIMIT are there already,
        # waiting or run, or where this outbox is closed, said either way.
        # One no worker can be started for is said failed, as one that
        # ran and failed is, and nothing raised: what it follows (a
        # change kept) is answered as made.
        def deliver(event)
            @lock.synchronize do
                forked
                exits
                lane = lane_of(event.kind)
                queued(lane, event) unless dropped?(lane, event)
            end
            nil
        end

        # Every event delivered done, or `within` seconds passed where
        # given: for tests, and for a server shutting down. An event
        # asking it waits for the others alone.
        def drain(within: nil)
            until_at = within && (clock + within)
            @lock.synchronize do
                forked
                while pending > own
                    left = until_at && (until_at - clock)
                    break if left && left <= 0
                    @idle.wait(@lock, left)
                end
            end
        end

        # Closed, for good: no event is taken any more (#deliver says it
        # dropped), what was delivered is done, `within` seconds at most
        # (nil: however long), and the workers end. Past that bound what
        # waits is dropped, said by its number, and what runs is ended as
        # at the process's exit, its ensures given as long again, all of
        # them together; one longer than that goes on alone, its worker
        # ending after it. Again, nothing.
        def close(within: EXIT_WAIT)
            @lock.synchronize do
                forked
                @closed = true
            end
            drain(within:)
            ended(@lock.synchronize { @lanes.each_value.map(&:closed) }, within)
            Exits.forget(self)
            nil
        end

        private

        # The workers of `lanes` (each what Lane#closed answers) ended,
        # but the one calling, an event's that closes its own outbox: it
        # ends after that event. `within` seconds at most, for all.
        def ended(lanes, within)
            dropped = lanes.sum(&:first)
            warn "sesam: outbox closed, #{dropped} dropped" if dropped.positive?
            workers = lanes.flat_map(&:last) - [Thread.current]
            joined(workers.each(&:kill), within)
        end

        def joined(workers, within)
            return workers.each(&:join) unless within
            until_at = clock + within
            workers.each { it.join([until_at - clock, 0].max) }
        end

        # Nothing queued, nothing pending, no worker, in this process.
        def emptied
            @lanes = {}
            @pid = Process.pid
        end

        # A bounded drain at this process's exit, asked for at its first
        # event: an outbox never delivered to waits for nothing.
        def exits
            return if @exits == @pid
            @exits = @pid
            Exits.expect(self)
        end

        def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        # Emptied in a process forked since: the parent's events, and
        # its workers (dead here), are the parent's.
        def forked
            emptied unless @pid == Process.pid
        end

        def lane_of(kind)
            key = APART.include?(kind) ? kind : :main
            @lanes[key] ||= Lane.new { |lane, event| run(lane, event) }
        end

        def pending = @lanes.each_value.sum(&:pending)

        # How many of those pending this thread runs: one where it is a
        # worker, else none.
        def own = @lanes.each_value.count { it.worker?(Thread.current) }

        # Whether `event` finds this outbox closed or its lane full, said
        # so.
        def dropped?(lane, event)
            why = @closed ? "closed" : ("full" if lane.full?)
            warn "sesam: outbox #{why}, #{event.kind} dropped" if why
            !why.nil?
        end

        # `event` queued in its lane, said failed where no worker could
        # be started for it (Lane#queued).
        def queued(lane, event)
            lane.queued(event)
        rescue ThreadError => e
            failed(event, e)
        end

        # An event run, whatever it raised or however long it ran: its
        # slot released, so that drain never waits on it; what is no
        # failure of an event's (a signal, an exit, no memory left)
        # still ends the worker, its slot released all the same, and its
        # lane has another in its place where events wait (Lane#left).
        def run(lane, event)
            Timeout.timeout(@timeout) { event.call }
            going = true
        rescue StandardError, ScriptError => e
            failed(event, e)
            going = true
        ensure
            released(lane, going)
        end

        def failed(event, error)
            warn "sesam: #{event.kind} failed: #{Sesam.failure(error)}"
        end

        # `lane`'s slot free, its worker, this thread, `going` on or
        # ending (killed, or by Thread.exit, among others).
        def released(lane, going)
            @lock.synchronize do
                lane.released
                lane.left(Thread.current) unless going
                @idle.broadcast
            end
        end
    end
end
