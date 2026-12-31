# frozen_string_literal: true

require "test_helper"

# A link-local IPv6 address is one person's only with the interface it
# is on (its zone), as a peer's is reported: given without one it would
# match no caller, and is refused, the message saying what to write.
class AddressLinkLocalTest < Minitest::Test
    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        @users.add("alice")
    end

    # fe80::/10, its first and last addresses included.
    def test_one_without_its_interface_is_refused
        %w[fe80::aa fe80:: febf:ffff:ffff:ffff:ffff:ffff:ffff:ffff]
            .each do |address|
                error = assert_raises(Sesam::Users::Error, address) do
                    @users.address!("alice", address)
                end
                assert_equal :address_link_local, error.said.code
                assert_includes error.message, "#{address}%IFACE"
            end
        assert_empty @users.addresses_of("alice")
    end

    def test_one_with_its_interface_names_its_caller
        @users.address!("alice", "fe80::aa%em0")
        assert_equal "alice", @users.address_owner("fe80::aa%em0")
        assert_nil @users.address_owner("fe80::aa%em1")
    end

    # Outside fe80::/10, and IPv4's own link-local range, written as
    # IPv6 too: none has a zone to give.
    def test_an_address_of_no_interface_is_kept
        %w[fe7f:ffff::1 fec0::1 2001:db8::1 169.254.1.1
           ::ffff:169.254.1.2].each { @users.address!("alice", it) }
        assert_equal 5, @users.addresses_of("alice").size
        assert_equal "alice", @users.address_owner("169.254.1.2")
    end

    # A peer is reported with one for a link-local address alone.
    def test_one_of_another_kind_with_an_interface_is_refused
        error = assert_raises(Sesam::Users::Error) do
            @users.address!("alice", "2001:db8::1%em0")
        end
        assert_equal :address_interface, error.said.code
        assert_empty @users.addresses_of("alice")
    end

    # A row kept without its interface can still be taken off.
    def test_one_kept_without_its_interface_is_removed
        @store.insert(:user_addresses, { address: "fe80::aa", user: "alice",
                                         created_at: 0 })
        @users.unaddress!("alice", "fe80::aa")
        assert_empty @users.addresses_of("alice")
    end
end
