# frozen_string_literal: true

require "test_helper"
require "shared_throttle_support"

# The file SharedThrottles share: whose it is, what it is refused for,
# and its being begun again or written anew.
class SharedThrottleFileTest < Minitest::Test
    include SharedThrottleSupport

    def test_it_is_its_owner_s_alone
        shared.failed!("k")
        assert_equal 0o600, File.stat(@counts).mode & 0o777
    end

    def test_it_outlives_those_who_wrote_it
        shared.failed!("k")
        assert shared.blocked?("k", 1)
    end

    # A path given by mistake: nothing of it is lost.
    def test_another_file_is_refused_and_left
        ["DB = 1\n", "secret", "sesam-throttle 2 900.0 x 1\n", "\n",
         "s", "sesam-throttle notes of mine", "\0\0PNG\n+ x\n"].each do |held|
            File.write(@counts, held)
            raised = assert_raises(Sesam::Error, held.inspect) { shared }
            assert_includes raised.message, "no throttle's file"
            assert_equal held, written
        end
    end

    def test_another_window_s_is_refused
        shared.failed!("k")
        before = written
        raised = assert_raises(Sesam::Error) { shared(window: 86_400) }
        assert_includes raised.message, "counts over 900.0 seconds"
        assert_equal before, written
    end

    # Emptied or removed under those counting: counted from nothing, by
    # all alike.
    def test_one_emptied_is_begun_again
        assert_begun_again { File.truncate(@counts, 0) }
    end

    def test_one_cut_to_its_first_line_is_begun_again
        assert_begun_again do
            File.truncate(@counts, written.lines.first.bytesize)
        end
    end

    def test_one_removed_is_begun_again
        assert_begun_again { File.unlink(@counts) }
    end

    # The clock of a machine started again begins at 0: a moment ahead
    # of it is of before. Gone from the file too, where one reading it
    # once the clock is there would count it.
    def test_a_failure_of_before_the_machine_started_is_dropped
        one = shared
        one.failed!("k", now: Sesam::Throttle.now + 500)
        one.failed!("j")
        assert_equal [false, true],
                     [shared.blocked?("k", 1), shared.blocked?("j", 1)]
        assert_equal 1, lines
    end

    def test_past_its_bound_it_is_written_anew_for_all
        one = shared
        other = shared
        other.failed!("kept")
        most = 3000.times.map { passing(one, "gone:#{it}") }.max
        assert_operator most, :<=, Shared::Journal::FLOOR + 200
        assert_equal [true, 1], [other.blocked?("kept", 1), other.size]
        assert_operator lines, :<, 3000
    end

    private

    def assert_begun_again
        one = shared
        other = shared
        one.failed!("k")
        assert other.blocked?("k", 1)
        yield
        other.failed!("j")
        assert_equal [false, true],
                     [one.blocked?("k", 1), one.blocked?("j", 1)]
    end

    # `key` counted and cleared; the file's size then.
    def passing(throttle, key)
        throttle.failed!(key)
        throttle.clear!(key)
        File.size(@counts)
    end
end
