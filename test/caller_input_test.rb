# frozen_string_literal: true

require "test_helper"

# What a caller hands the core is refused as sesam refuses it, a
# Users::Error or a Message, never a Ruby error raised on the way: a
# key's id that is no number, a password that is not text, an address
# a dual-stack socket writes as IPv4 mapped into IPv6.
class CallerInputTest < Minitest::Test
    def setup
        @users = Sesam::Users.new(TestStore.fresh)
        @users.add("alice")
    end

    def test_a_key_id_of_nil_is_a_malformed_id
        error = assert_raises(Sesam::Users::Error) { @users.unkey("alice", nil) }
        assert_equal :key_id_malformed, error.said.code
    end

    def test_a_password_not_valid_utf8_is_refused
        bytes = (+"a long enough password \xFF").force_encoding("UTF-8")
        said = Sesam::Password.refusal(bytes)
        assert_equal :password_malformed, said&.code,
                     "a password not valid UTF-8 was not refused"
    end

    # Kept as the IPv4 address it is (Networks.canonical), so that the
    # peer the socket reports either way is the user's.
    def test_an_ipv4_mapped_address_is_kept_as_its_ipv4
        @users.address!("alice", "::ffff:192.0.2.7")
        assert_equal ["192.0.2.7"], @users.addresses_of("alice"),
                     "the mapped spelling was kept"
        assert_equal "alice", @users.address_owner("192.0.2.7")
        assert_equal "alice", @users.address_owner("::ffff:192.0.2.7")
    end
end
