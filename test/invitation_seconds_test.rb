# frozen_string_literal: true

require "test_helper"

# An invitation lasts some time: one of no time, or less, would open
# nothing, and have withdrawn the one open before it.
class InvitationSecondsTest < Minitest::Test
    def setup
        @users = Sesam::Users.new(TestStore.fresh)
        @users.add("alice")
    end

    def test_none_is_issued_for_no_time
        open = @users.invite("alice")
        [0, -5, -0.5, Float::NAN, Float::INFINITY, "60"].each do |seconds|
            [true, false].each do |recovery|
                assert_raises(ArgumentError, seconds.inspect) do
                    @users.invite("alice", seconds:, recovery:)
                end
            end
        end
        assert_equal "alice", @users.invitation(open)&.user
    end

    def test_a_second_is_enough
        refute_nil @users.invitation(@users.invite("alice", seconds: 1))
    end
end
