# frozen_string_literal: true

require "web_support"

# A LAN or a proxy named by a link-local address is on the interface
# it is written with: the same address on another one is another
# machine, neither on the LAN nor believed about whom it forwards.
class AccessLinkLocalTest < Minitest::Test
    include WebSupport

    def test_a_lan_is_its_interface_s_alone
        lan = access(lan: ["fe80::%em0/64"])
        assert_equal "lan:fe80::9%em0",
                     lan.caller_for(from("fe80::9%em0")).name
        assert_predicate lan.caller_for(from("fe80::9%em1")), :refused?
    end

    def test_a_proxy_is_its_interface_s_alone
        behind = access(lan: ["192.0.2.0/24"], proxies: ["fe80::1%em0"])
        said = { "HTTP_FORWARDED" => "for=#{LAN}" }
        assert_equal "lan:#{LAN}",
                     behind.caller_for(from("fe80::1%em0", **said)).name
        other = from("fe80::1%em1", **said)
        assert_predicate behind.caller_for(other), :refused?
        assert_equal "fe80::1%em1", behind.reading(other).client
    end

    def test_a_setting_without_the_interface_is_refused
        { lan: ["fe80::/10"], proxies: ["fe80::1"] }.each do |key, given|
            error = assert_raises(Sesam::Networks::Error) do
                settings(key => given)
            end
            assert_match(/\A#{key}: /, error.message)
        end
    end
end
