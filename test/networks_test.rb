# frozen_string_literal: true

require "test_helper"

# Networks asked about one address: a network is none, nor counted as
# its first address once written out.
class NetworksTest < Minitest::Test
    def test_a_network_is_not_one_address
        lan = Sesam::Networks.new(["10.0.0.0/8", "2001:db8::/32"])
        refute lan.include?("10.0.0.0/8")
        refute lan.include?("2001:db8::/48")
        assert lan.include?("10.1.2.3")
        assert lan.include?("::ffff:10.1.2.3")
    end

    # IPAddr is mutable (prefix=): an entry kept as given would let the
    # caller widen a frozen Settings' LAN afterwards.
    def test_a_network_given_is_copied_not_kept
        given = IPAddr.new("192.0.2.0/24")
        lan = Sesam::Networks.new([given])
        given.prefix = 0
        refute lan.include?("10.1.2.3")
        assert lan.include?("192.0.2.9")
        assert lan.to_a.all?(&:frozen?)
        refute_same given, lan.to_a.first
    end

    def test_a_network_is_written_as_given
        assert_equal "10.0.0.0/8", Sesam::Networks.canonical("10.0.0.0/8")
        assert_equal "10.1.2.3", Sesam::Networks.canonical("::ffff:10.1.2.3")
        assert_equal "unknown", Sesam::Networks.canonical("unknown")
    end

    # Counted as one subscriber: an IPv6 address by its /64, the rest
    # as compared.
    def test_an_ipv6_address_is_counted_by_its_subscriber_prefix
        counted = Sesam::Networks.method(:counted)
        assert_equal "2001:db8:1:2::/64", counted.call("2001:db8:1:2:aa::7")
        assert_equal "10.1.2.3", counted.call("::ffff:10.1.2.3")
        assert_equal "unknown", counted.call("unknown")
        assert_equal "", counted.call("")
    end
end

# A network written as mapped IPv4 (::ffff:a.b.c.d/n) is its IPv4
# network, compared as peers are; an IPv6 network holding the whole
# mapped range would read as every IPv4 address and match none.
class NetworksMappedTest < Minitest::Test
    def test_a_mapped_entry_is_its_ipv4
        assert Sesam::Networks.new(["::ffff:192.0.2.5"]).include?("192.0.2.5")
        mapped = Sesam::Networks.new(["::ffff:192.0.2.0/120"])
        assert mapped.include?("192.0.2.77")
        refute mapped.include?("192.0.3.1")
        written = mapped.to_a.map { "#{it}/#{it.prefix}" }
        assert_equal ["192.0.2.0/24"], written
    end

    def test_a_network_holding_the_mapped_range_is_refused
        ["::/0", "::/64", "::ffff:0:0/95"].each do |net|
            error = assert_raises(Sesam::Networks::Error) do
                Sesam::Networks.new([net], "lan")
            end
            assert_match(/\Alan: /, error.message)
        end
        assert Sesam::Networks.new(["2001:db8::/32"]).include?("2001:db8::1")
    end
end
