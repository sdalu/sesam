# frozen_string_literal: true

require "test_helper"
require "shared_throttle_support"

# What one SharedThrottle counts, another on its file counts too.
class SharedThrottleTest < Minitest::Test
    include SharedThrottleSupport

    def test_a_failure_counts_for_the_other
        one = shared
        other = shared
        5.times { one.failed!("k") }
        assert other.blocked?("k", 5)
        refute other.blocked?("j", 5)
        assert_in_delta 900, other.retry_in("k", 5), 2
    end

    def test_a_try_taken_back_is_for_the_other
        one = shared
        other = shared
        now = Sesam::Throttle.now
        assert_nil one.attempt!("k", 1, now:)
        assert other.attempt!("k", 1)
        other.release!("k", now)
        assert_nil one.attempt!("k", 1)
    end

    def test_what_one_clears_is_clear_for_the_other
        one = shared
        other = shared
        %w[try:a@1 try:a@2 try:b@1].each { one.failed!(it) }
        other.clear_prefix!("try:a@")
        assert_equal [false, false, true], blocked(one)
        other.clear!("try:b@1")
        refute one.blocked?("try:b@1", 1)
        one.failed!("k")
        one.clear_prefix!("")
        assert_equal 0, other.size
    end

    # A key is its bytes: a newline breaks nothing, and the encoding it
    # is given in makes it no other key.
    def test_any_key_is_kept
        key = "é\n+ x\u0000"
        one = shared
        one.failed!(key)
        assert shared.blocked?(key, 1)
        assert one.blocked?(key.b, 1)
        one.failed!("")
        assert shared.blocked?("", 1)
    end

    # As a Throttle alone would, whichever of them is asked. At moments
    # past, whatever the clock: one ahead of it is of another start.
    def test_it_counts_as_a_throttle_does
        alone = Sesam::Throttle.new(window: 50)
        three = Array.new(3) { shared(window: 50) }
        draw = Random.new(7)
        first = Sesam::Throttle.now - 600
        600.times do |n|
            assert_same_answer(alone, three[draw.rand(3)],
                               drawn(draw, first + n))
        end
        assert_equal alone.size, three.last.size
    end

    # A try past the limit, a question, a key cleared that was not
    # there: nothing to tell.
    def test_what_changes_nothing_writes_nothing
        one = shared
        one.failed!("k")
        before = written
        one.attempt!("k", 1)
        one.blocked?("j", 1)
        one.clear!("j")
        one.clear_prefix!("j")
        one.release!("k", 1.0)
        assert_equal before, written
    end

    def test_its_window_is_checked_and_said
        assert_equal 900, shared.window
        assert_raises(ArgumentError) { Shared.new(@counts, window: 0) }
    end

    def test_a_setting_takes_it
        store = Sesam::JsonStore.new("#{@path}.s")
        given = { app: "app", api_keys: true }
        daily = Shared.new("#{@counts}.day", window: 86_400)
        made = Sesam::Settings.new(store:, throttle: shared,
                                   recovery_daily: daily, **given)
        assert_same daily, made.recovery_daily
    end

    # The day's count and the other on one file would be one counter.
    def test_one_file_for_both_settings_is_refused
        given = { app: "app", api_keys: true, throttle: shared,
                  recovery_daily: shared }
        store = Sesam::JsonStore.new("#{@path}.s")
        raised = assert_raises(Sesam::Error) do
            Sesam::Settings.new(store:, **given)
        end
        assert_includes raised.message, "its own counter"
    end

    private

    def blocked(throttle)
        %w[try:a@1 try:a@2 try:b@1].map { throttle.blocked?(it, 1) }
    end

    def assert_same_answer(alone, one, asked)
        same = answer(alone, asked) == answer(one, asked)
        assert same, asked.inspect
    end

    # A call drawn: most count, some forget.
    def drawn(draw, now)
        key = "#{%w[a b].sample(random: draw)}@#{draw.rand(3)}"
        case draw.rand(10)
        when 0 then [:clear!, key]
        when 1 then [:clear_prefix!, key[0..1]]
        when 2 then [:release!, key, now - draw.rand(5)]
        when 3 then [:retry_in, key, 3, { now: }]
        else [:attempt!, key, 3, { now: }]
        end
    end

    # What a route reads of a call: the wait, where it asks one.
    def answer(throttle, asked)
        name, *given = asked
        named = given.last.is_a?(Hash) ? given.pop : {}
        said = throttle.public_send(name, *given, **named)
        said if %i[attempt! retry_in].include?(name)
    end
end
