# frozen_string_literal: true

require "bigdecimal"

require "test_helper"

# A Throttle's window is the seconds a failure is counted for: one that
# is no real, finite number above 0 is refused when the Throttle is
# made, since none or less would count nothing, and lift every limit
# without a word.
class ThrottleWindowTest < Minitest::Test
    NONE = [0, -5, 0.0, nil, "900", :day, Float::NAN, Float::INFINITY,
            Complex(900, 1), Complex(900, 0)].freeze

    def test_a_window_that_is_no_time_is_refused
        NONE.each do |window|
            error = assert_raises(ArgumentError, window.inspect) do
                Sesam::Throttle.new(window:)
            end
            assert_match(/\Awindow: /, error.message)
        end
    end

    def test_any_real_number_of_seconds_is_a_window
        [1, 0.5, 900, Rational(3, 2), BigDecimal("1.5")].each do |window|
            throttle = Sesam::Throttle.new(window:)
            throttle.failed!("k", now: 0)
            assert throttle.blocked?("k", 1, now: window), window.inspect
            refute throttle.blocked?("k", 1, now: window + 1), window.inspect
        end
    end
end
