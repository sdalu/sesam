# frozen_string_literal: true

require "test_helper"
require "shared_throttle_support"

# A process forked as another thread goes through the keys counts new
# ones all the same, whichever throttle.
class ThrottleForkTest < Minitest::Test
    include SharedThrottleSupport

    # A prefix that says it is being compared, and waits.
    class Slow
        def initialize(met, go)
            @met = met
            @go = go
        end

        def b = self

        def to_str
            @met << true
            @go.pop
            "try:"
        end
    end

    def test_a_throttle
        assert_counting(Sesam::Throttle.new(window: 900))
    end

    def test_a_shared_one
        assert_counting(shared)
    end

    private

    def assert_counting(throttle)
        throttle.failed!("try:a")
        met, go = Array.new(2) { Queue.new }
        thread = Thread.new { throttle.clear_prefix!(Slow.new(met, go)) }
        assert met.pop(timeout: WITHIN)
        child = forked { throttle.failed!("new") || true }
        go.close
        thread.join
        assert_done(child)
    end
end
