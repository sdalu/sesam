# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "shared_throttle_support"

# What a SharedThrottle makes of a write that stopped or failed, and of
# lines it never wrote.
class SharedThrottleCutTest < Minitest::Test
    include SharedThrottleSupport

    # Stopped as it is written anew, it is as it was.
    def test_a_failed_renewal_loses_nothing
        one = shared
        one.failed!("k")
        before = written
        assert_raises(Errno::ENOSPC) { renewed_in_vain(one) }
        assert written.start_with?(before)
        refute_path_exists "#{@counts}.new"
        assert shared.blocked?("k", 1)
    end

    # A write that fails is no count kept here and unknown elsewhere.
    def test_a_failed_write_is_read_again
        one = shared
        journal = one.instance_variable_get(:@journal)
        journal.stub(:add, ->(_) { raise Errno::ENOSPC }) do
            assert_raises(Errno::ENOSPC) { one.failed!("k") }
        end
        refute one.blocked?("k", 1)
        one.failed!("k")
        assert shared.blocked?("k", 1)
    end

    # A process killed as it wrote: what it had not finished is no
    # change, and the next one's is whole.
    def test_a_line_cut_short_is_dropped
        one = shared
        one.failed!("k")
        File.write(@counts, "+ #{"a2" * 99}", mode: "a")
        one.failed!("j")
        assert_equal [true, false, true],
                     [shared.blocked?("k", 1), shared.blocked?("k", 2),
                      shared.blocked?("j", 1)]
    end

    # Lines of no form this writes are no change, and no error for good.
    def test_a_line_of_another_form_is_passed_over
        one = shared
        one.failed!("k")
        File.write(@counts, "- aw== \nx ag== 12.0\n+ aw==\n- aw== 1\0\n\n",
                   mode: "a")
        assert_equal 1, shared.size
        one.failed!("j")
        assert shared.blocked?("j", 1)
    end

    # Emptied by something else just as a change is written at its place:
    # a hole, then the change. Begun again, not refused for good.
    def test_one_emptied_as_it_is_written_is_begun_again
        one = shared
        one.failed!("k")
        emptied_as_it_writes(one)
        assert written.start_with?("\0")
        one.failed!("j")
        assert_equal [false, true],
                     [shared.blocked?("k", 1), shared.blocked?("j", 1)]
    end

    def test_a_hole_alone_is_begun_again
        File.binwrite(@counts, "\0" * 300)
        shared.failed!("k")
        assert shared.blocked?("k", 1)
    end

    private

    # A failure counted, the file emptied once its place was read.
    def emptied_as_it_writes(throttle)
        journal = throttle.instance_variable_get(:@journal)
        put = journal.method(:put)
        late = lambda do |*given|
            File.truncate(@counts, 0)
            put.call(*given)
        end
        journal.stub(:put, late) { throttle.failed!("k") }
    end

    # Failures counted until the file is to be written anew, which fails.
    def renewed_in_vain(throttle)
        File.stub(:rename, ->(*) { raise Errno::ENOSPC }) do
            3000.times { throttle.failed!("gone:#{it}") }
        end
    end
end
