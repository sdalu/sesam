# frozen_string_literal: true

module Sesam
    # Challenges spent, remembered until they would have lapsed anyway: a
    # ceremony's challenge rides in a signed cookie the client holds, so
    # dropping the cookie spends it for an honest client only, and one
    # who kept it could replay the same answer (a synced passkey's
    # counter stays at 0 and cannot tell). In memory, as Throttle: one
    # process serves, and a restart forgets only what lapses within the
    # window.
    class Spent
        # Entries are kept in the order they were spent, which is their
        # expiry's (one window for all): a spend drops the lapsed ones
        # from the front and stops at the first live one, never looking
        # at every entry.
        def initialize(window:)
            @window = window
            @seen   = {}
            @lock   = Mutex.new
        end

        # Whether `value` was not spent yet; spent from now on.
        def spend!(value, now: Time.now)
            @lock.synchronize do
                lapse(now)
                next false if live?(value, now)
                @seen.delete(value)
                @seen[value] = now
                true
            end
        end

        # Whether `value` was spent within the window, spending nothing.
        def spent?(value, now: Time.now)
            @lock.synchronize { live?(value, now) }
        end

        private

        # The front's lapsed entries dropped. A moment given out of order
        # (a clock set back) may leave a lapsed one behind a live one:
        # live? still judges it by its own age.
        def lapse(now)
            while (oldest = @seen.first) && now - oldest[1] > @window
                @seen.shift
            end
        end

        def live?(value, now)
            at = @seen[value]
            !at.nil? && now - at <= @window
        end
    end
end
