# frozen_string_literal: true

require "web_support"

# The day's count of links mailed a name is a setting, as the throttle
# is (`recovery_daily:`): an application serving from several
# processes can give one they share, and one that is no counter is
# refused when the Settings is made.
class RecoveryDailySettingTest < Minitest::Test
    include WebSupport

    # A counter that counts nothing and says what it was asked.
    class Spy
        attr_reader :asked

        def initialize
            @asked = []
        end

        def attempt!(key, limit, **)
            @asked << [key, limit]
            nil
        end

        def release!(*) = nil
        def retry_in(*, **) = nil
        def clear!(*) = nil
        def clear_prefix!(*) = nil
    end

    def setup
        super
        @profiles["alice"] = { email: "alice@example.org" }
    end

    def test_the_day_s_count_given_is_the_one_counting
        spy = Spy.new
        @given = { recovery: {}, recovery_daily: spy }
        assert_same spy, app.test_settings.recovery_daily
        assert_equal 202, call(:post, "/session/recover", { who: "alice" })
        refute_empty spy.asked, "the day's count given counted nothing"
    end

    def test_a_day_s_count_that_is_no_counter_is_refused
        [5, Object.new].each do |given|
            error = assert_raises(Sesam::Settings::Error) do
                settings(recovery: {}, recovery_daily: given)
            end
            assert_match(/\Arecovery_daily: /, error.message)
        end
    end

    # One object for both would count each ask twice under the one key,
    # by the window's limit and by the day's.
    def test_the_day_s_count_is_not_the_throttle
        shared = Sesam::Throttle.new(window: 86_400)
        error = assert_raises(Sesam::Settings::Error) do
            settings(recovery: {}, throttle: shared, recovery_daily: shared)
        end
        assert_match(/\Arecovery_daily: .*own counter/, error.message)
    end

    def test_unless_given_the_day_s_count_is_a_day_long
        assert_equal 86_400, settings.recovery_daily.window
    end
end
