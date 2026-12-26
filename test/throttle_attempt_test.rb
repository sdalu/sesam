# frozen_string_literal: true

require "test_helper"

# A try counted before it is checked (Throttle#attempt!), under the
# throttle's lock: however many come at once, no more than the limit
# are let through; one proved right takes back its count
# (Throttle#release!).
class ThrottleAttemptTest < Minitest::Test
    Throttle = Sesam::Throttle
    NOW = Time.utc(2026, 11, 15, 12)
    LIMIT = 5

    def test_tries_at_once_let_no_more_than_the_limit_through
        throttle = Throttle.new(window: 900)
        through = Queue.new
        Array.new(40) do |try|
            Thread.new do
                through << try if throttle.attempt!("k", LIMIT, now: NOW).nil?
            end
        end.each(&:join)
        assert_equal LIMIT, through.size, "more tries let through than limit"
    end

    # Past the limit, the wait retry_in says, and nothing recorded.
    def test_past_the_limit_the_wait_is_said_and_nothing_counted
        throttle = Throttle.new(window: 900)
        LIMIT.times { throttle.attempt!("k", LIMIT, now: NOW) }
        assert_equal 801, throttle.attempt!("k", LIMIT, now: NOW + 100),
                     "the wait is not retry_in's"
        assert_nil throttle.retry_in("k", LIMIT + 1, now: NOW + 100),
                   "a refused try was counted"
    end

    # A try proved right takes back its one moment, no other.
    def test_a_release_takes_back_one_moment
        throttle = Throttle.new(window: 900)
        (LIMIT - 1).times { throttle.attempt!("k", LIMIT, now: NOW) }
        throttle.attempt!("k", LIMIT, now: NOW + 1)
        throttle.release!("k", NOW + 1)
        assert_nil throttle.retry_in("k", LIMIT, now: NOW + 2),
                   "the release took back nothing"
        throttle.attempt!("k", LIMIT, now: NOW + 3)
        assert throttle.blocked?("k", LIMIT, now: NOW + 3),
               "the release took back more than its moment"
    end

    def test_the_last_moment_released_forgets_the_key
        throttle = Throttle.new(window: 900)
        throttle.attempt!("k", LIMIT, now: NOW)
        throttle.release!("k", NOW)
        assert_equal 0, throttle.size, "a key with nothing counted is kept"
    end
end
