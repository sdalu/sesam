# frozen_string_literal: true

require "web_support"

# A proxy written as a dual-stack socket reports it (::ffff:a.b.c.d)
# is the same proxy as its IPv4: the peer is compared as its IPv4, so
# a list kept as written would never know it, and the proxy's own
# address, on the LAN, would admit everyone it forwards.
class AccessMappedProxyTest < Minitest::Test
    include WebSupport

    OUTER  = "192.0.2.5"
    REMOTE = "203.0.113.7"

    def access = super(lan: ["192.0.2.0/24"], proxies: ["::ffff:#{OUTER}"])

    def test_a_caller_through_a_mapped_proxy_is_not_the_lan
        env = from(OUTER, "HTTP_FORWARDED" => "for=#{REMOTE}")
        assert_predicate access.caller_for(env), :refused?
        assert_equal REMOTE, access.reading(env).client
    end
end
