# frozen_string_literal: true

require "test_helper"

# A hop's node (RFC 7239 section 6): a bracketed IPv6 followed by
# nothing or by a port, an IPv4 by nothing or by a port, a port being
# digits or an obfuscated "_name"; anything else after the address is
# a malformed hop (""), as an element malformed is.
class ForwardedNodeTest < Minitest::Test
    def fors(value) = Sesam::Forwarded.fors("for=\"#{value}\"")

    def test_a_port_after_the_address_is_taken_off
        { "[2001:db8::1]" => "2001:db8::1",
          "[2001:db8::1]:4711" => "2001:db8::1",
          "[2001:db8::1]:_hidden" => "2001:db8::1",
          "192.0.2.7" => "192.0.2.7",
          "192.0.2.7:8080" => "192.0.2.7",
          "192.0.2.7:_x.1-y" => "192.0.2.7" }.each do |value, address|
            assert_equal [address], fors(value), "#{value} was not read"
        end
    end

    def test_anything_else_after_the_address_is_a_malformed_hop
        %w[[2001:db8::1]x [2001:db8::1]: [2001:db8::1]:port
           [2001:db8::1]:80x [2001:db8::1]:123456 192.0.2.7:
           192.0.2.7:http 192.0.2.7:80/ 192.0.2.7:_].each do |value|
            assert_equal [""], fors(value), "#{value} was taken"
        end
    end
end
