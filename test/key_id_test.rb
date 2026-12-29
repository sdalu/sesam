# frozen_string_literal: true

require "test_helper"

# A key's id is its number in decimal: a text Ruby reads as a number
# of another base, or as one with more around it, removes no key.
class KeyIdTest < Minitest::Test
    def setup
        @users = Sesam::Users.new(TestStore.fresh)
        @users.add("alice")
        12.times { @users.key("alice") }
    end

    def test_what_is_no_decimal_number_is_refused
        ["0b11", "0x3", "1_0", " 5\n", "-1", "2.9", 2.9, "", nil].each do |id|
            error = assert_raises(Sesam::Users::Error, id.inspect) do
                @users.unkey("alice", id)
            end
            assert_equal :key_id_malformed, error.said.code
        end
        assert_equal 12, @users.keys_of("alice").size
    end

    def test_a_leading_zero_is_decimal
        @users.unkey("alice", "010")
        @users.unkey("alice", "11")
        @users.unkey("alice", 12)
        assert_equal (1..9).to_a, @users.keys_of("alice").map(&:id).sort
    end
end
