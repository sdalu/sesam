# frozen_string_literal: true

require "test_helper"

# Failures counted per key over a window; the count keeps only what
# still counts.
class ThrottleTest < Minitest::Test
    Throttle = Sesam::Throttle
    NOW = Time.utc(2026, 11, 15, 12)

    def test_failures_counted_in_the_window
        throttle = Throttle.new(window: 900)
        5.times { throttle.failed!("k", now: NOW) }
        assert throttle.blocked?("k", 5, now: NOW + 899)
        refute throttle.blocked?("k", 5, now: NOW + 901)
    end

    # How long until a key is free: until enough of its failures lapse
    # to fall under the limit; none when it is under already.
    def test_the_time_left_is_said
        throttle = seven_failures
        assert_equal 821, throttle.retry_in("k", 5, now: NOW + 100)
        assert_nil throttle.retry_in("k", 8, now: NOW + 100)
    end

    # A failure counts until strictly past the window: at its very end
    # the key is still blocked, and the time said is never 0.
    def test_the_time_left_ends_past_the_window
        throttle = seven_failures
        assert_equal 1, throttle.retry_in("k", 5, now: NOW + 920)
        assert throttle.blocked?("k", 5, now: NOW + 920)
        assert_nil throttle.retry_in("k", 5, now: NOW + 920.001)
    end

    def test_a_key_cleared_starts_again
        throttle = Throttle.new(window: 900)
        5.times { throttle.failed!("k", now: NOW) }
        throttle.clear!("k")
        refute throttle.blocked?("k", 5, now: NOW)
    end

    def test_keys_are_counted_apart
        throttle = Throttle.new(window: 900)
        5.times { throttle.failed!("a", now: NOW) }
        refute throttle.blocked?("b", 5, now: NOW)
    end

    def test_unknown_keys_are_not_kept
        throttle = Throttle.new(window: 900)
        1000.times { throttle.blocked?("try:#{it}", 5, now: NOW) }
        throttle.failed!("try:x", now: NOW)
        throttle.blocked?("try:x", 5, now: NOW + 901)
        assert_equal 0, throttle.size
    end

    # Past SWEEP keys, a failure drops every key whose failures lapsed.
    def test_many_keys_are_swept
        throttle = Throttle.new(window: 900)
        Throttle::SWEEP.times { throttle.failed!("old:#{it}", now: NOW) }
        throttle.failed!("new", now: NOW + 901)
        assert_equal 1, throttle.size
    end

    # Keys still counting are not walked at every failure: once a sweep
    # leaves them, the next waits for twice as many.
    def test_keys_still_counting_are_not_swept_each_time
        throttle = Sweeps.new(window: 900)
        (2 * Throttle::SWEEP).times { throttle.failed!("live:#{it}", now: NOW) }
        assert_equal 1, throttle.sweeps
    end

    # Failures of "k" every 10 seconds from NOW to NOW + 60.
    def seven_failures
        throttle = Throttle.new(window: 900)
        7.times { throttle.failed!("k", now: NOW + (10 * it)) }
        throttle
    end

    # A Throttle telling how often it swept.
    class Sweeps < Throttle
        attr_reader :sweeps

        def initialize(...)
            super
            @sweeps = 0
        end

        private

        def sweep(now)
            @sweeps += 1
            super
        end
    end

    # Two threads read the clock, then wait for each other: the later
    # moment is counted first.
    def test_moments_counted_out_of_order_free_a_key_as_in_order
        throttle = Sesam::Throttle.new(window: 10)
        [5, 1].each { |now| throttle.attempt!("k", 2, now:) }
        waits = [6, 11, 12].map { |now| throttle.retry_in("k", 2, now:) }
        assert_equal [6, 1, nil], waits
    end
end
