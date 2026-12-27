# frozen_string_literal: true

require "minitest/mock"

require "test_helper"

# A Throttle counts on the monotonic clock, not the wall's: a clock
# stepped back neither stretches a count nor one stepped ahead wipes
# it (the count is in memory, one process, so a monotonic moment is
# one it can compare). `now:` stays given, a monotonic number.
class ThrottleMonotonicTest < Minitest::Test
    WALL = Time.utc(2026, 11, 15, 12)

    def setup
        @throttle = Sesam::Throttle.new(window: 900)
        at(1000.0, WALL) { 5.times { @throttle.failed!("k") } }
    end

    def test_a_clock_stepped_back_does_not_stretch_a_count
        wait = at(1010.0, WALL - 3600) { @throttle.retry_in("k", 5) }
        assert_equal 891, wait, "the wall clock's step stretched the count"
    end

    def test_a_clock_stepped_ahead_does_not_wipe_a_count
        blocked = at(1010.0, WALL + 3600) { @throttle.blocked?("k", 5) }
        assert blocked, "the wall clock's step wiped the count"
    end

    def test_a_try_counted_and_released_by_its_moment
        moment = at(1020.0, WALL) do
            @throttle.attempt!("j", 5)
            Sesam::Throttle.now
        end
        @throttle.release!("j", moment)
        assert_equal 1, @throttle.size, "a released try is still counted"
    end

    # At the moment retry_in says, free; a second before, not (asked
    # in that order, as a monotonic clock asks).
    def test_the_wait_said_is_enough_and_no_more
        wait = @throttle.retry_in("k", 5, now: 1000.25)
        assert_equal 900, wait
        assert @throttle.blocked?("k", 5, now: 1000.25 + wait - 1)
        refute @throttle.blocked?("k", 5, now: 1000.25 + wait)
    end

    private

    # The block run with the monotonic clock at `mono` and the wall's
    # at `wall`.
    def at(mono, wall, &)
        Process.stub(:clock_gettime, mono) { Time.stub(:now, wall, &) }
    end
end
