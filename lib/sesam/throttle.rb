# frozen_string_literal: true

module Sesam
    # Failures counted per key over a window (a name tried from one
    # client, a client, a client looking up invitations): past the
    # limit the caller names, refused until the oldest failure falls
    # out of the window. Never a name alone: anyone knowing a name
    # could then keep its owner out from elsewhere. In memory, so for
    # an application served by one process (puma's `workers 0`): a
    # restart forgetting the count costs a guesser one window. Only keys
    # with failures still in the window are kept, so that asking about
    # anything else costs nothing; when there are many, every stale
    # one goes, and the next sweep waits until there are twice as many
    # as were left, so that keys still counting do not make every
    # failure walk them all. Moments are the monotonic clock's
    # (Throttle.now), so that a step of the wall clock neither stretches
    # a count nor wipes it: a moment given (`now:`) is one of its
    # numbers.
    class Throttle
        # Keys past which a failure sweeps out every stale one, at the
        # fewest.
        SWEEP = 1000

        # The seconds a failure is counted for.
        attr_reader :window

        # This process's monotonic moment, in seconds.
        def self.now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        # window: in seconds, a real, finite number above 0
        # (ArgumentError else): one of 0 or less counts nothing, so that
        # no limit would hold.
        def initialize(window:)
            @window = window!(window)
            @hits   = {}
            @lock   = Mutex.new
            @sweep  = SWEEP
        end

        def blocked?(key, limit, now: Throttle.now)
            @lock.synchronize { recent(key, now).size >= limit }
        end

        # The seconds until `key` falls under `limit`, as a whole number
        # after which it is free (the time left, its fraction dropped,
        # and one more: a failure counts until strictly past the
        # window); nil when it is not blocked. Refused tries are not
        # failures, so waiting that long is enough for one more try.
        def retry_in(key, limit, now: Throttle.now)
            @lock.synchronize { wait(recent(key, now), limit, now) }
        end

        def failed!(key, now: Throttle.now)
            @lock.synchronize { record(key, now) }
        end

        # A try counted before it is checked, in one step: the seconds
        # to wait (as #retry_in says them) where `key` is at `limit`
        # already, nothing counted; else `now` counted as a failure, and
        # nil. Tries at once are then let through `limit` at most, where
        # a check and a count apart would let them all pass the check
        # first. A try proved right takes its moment back (#release!).
        def attempt!(key, limit, now: Throttle.now)
            @lock.synchronize do
                waited = wait(recent(key, now), limit, now)
                record(key, now) unless waited
                waited
            end
        end

        # The one failure counted at `at` for `key` taken back: the try
        # #attempt! counted proved right.
        def release!(key, at)
            @lock.synchronize do
                kept = @hits[key] or next
                index = kept.index(at)
                kept.delete_at(index) if index
                @hits.delete(key) if kept.empty?
            end
        end

        def clear!(key) = @lock.synchronize { @hits.delete(key) }

        # Every key starting with `prefix` forgotten: one name tried
        # from anywhere ("try:alice@").
        def clear_prefix!(prefix)
            @lock.synchronize do
                @hits.delete_if { |key, _| key.start_with?(prefix) }
            end
        end

        # How many keys are kept.
        def size = @lock.synchronize { @hits.size }

        private

        def window!(given)
            return given if given.is_a?(Numeric) && given.real? &&
                            given.finite? && given.positive?
            raise ArgumentError, "window: seconds, a finite number above " \
                                 "0, not #{given.inspect}"
        end

        def wait(kept, limit, now)
            return if kept.size < limit
            (kept[kept.size - limit] + @window - now).floor + 1
        end

        # In the order of the moments, whatever theirs here: a thread
        # reads the clock, then waits for the lock.
        def record(key, now)
            sweep(now) if @hits.size >= @sweep
            @hits[key] = (recent(key, now) << now).sort!
        end

        # The key's failures in the window; the key forgotten when
        # none is left.
        def recent(key, now)
            kept = (@hits[key] || []).reject { now - it > @window }
            kept.empty? ? @hits.delete(key) : @hits[key] = kept
            kept
        end

        # Every stale key dropped; the next sweep at twice the keys
        # left, SWEEP at the fewest: a sweep costs the keys it walks, so
        # spread over as many failures, each costs a few at most.
        def sweep(now)
            @hits.each_key.to_a.each { recent(it, now) }
            @sweep = [SWEEP, 2 * @hits.size].max
        end
    end
end
