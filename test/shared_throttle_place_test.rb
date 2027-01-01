# frozen_string_literal: true

require "test_helper"
require "shared_throttle_support"

# Where a SharedThrottle's file may be, and what becomes of one
# replaced while it is used.
class SharedThrottlePlaceTest < Minitest::Test
    include SharedThrottleSupport

    def test_a_directory_not_there_is_said_at_once
        assert_raises(Errno::ENOENT) { Shared.new("#{@path}/no/x", window: 9) }
    end

    # Not weeks later, when the file is first written anew.
    def test_a_directory_not_writable_is_said_at_once
        skip "root writes anywhere" if Process.euid.zero?
        Dir.mkdir(dir = "#{@path}.dir")
        Shared.new("#{dir}/x", window: 9)
        File.chmod(0o500, dir)
        raised = assert_raises(Sesam::Error) do
            Shared.new("#{dir}/x", window: 9)
        end
        assert_includes raised.message, dir
    ensure
        File.chmod(0o700, dir) if dir
    end

    # Written anew, a link would be replaced, and those given the file
    # itself left on another.
    def test_by_a_link_it_is_the_file_s
        one = shared
        File.symlink(@counts, "#{@counts}.link")
        linked = Shared.new("#{@counts}.link", window: 900)
        3000.times { linked.failed!("k") }
        assert one.blocked?("k", 3000)
        assert_equal one, linked
    end

    # Waiting for the lock of a file another writes anew meanwhile: the
    # count goes to the new one.
    def test_one_replaced_while_waited_for
        one = shared
        waiting = held_while_replaced { one.failed!("k") }
        assert waiting.join(WITHIN)
        assert shared.blocked?("k", 1)
    end

    private

    # A thread running the block, once it waited for the file this held,
    # a copy in its place.
    def held_while_replaced(&)
        File.open(@counts) do |file|
            file.flock(File::LOCK_EX)
            Thread.new(&).tap do |thread|
                Timeout.timeout(WITHIN) { Thread.pass until thread.stop? }
                FileUtils.cp(@counts, "#{@counts}.copy")
                File.rename("#{@counts}.copy", @counts)
            end
        end
    end
end
