# frozen_string_literal: true

require "web_support"

# docs/proxies.md's Apache lines, read back out of its Markdown and
# written as Apache would for a client: the client is the caller, and the
# Host it warns of copying would make a stranger the LAN's.
class ApacheForwardedTest < Minitest::Test
    include WebSupport

    PROXY = "127.0.0.1"
    GUIDE = File.read(File.expand_path("../docs/proxies.md", __dir__))
    LINE = /^RequestHeader set Forwarded "expr=(.+)"$/
    APPENDED = /^ +RequestHeader append Forwarded "expr=(.+)"$/
    FIRST = GUIDE[/^<If "-R '(.+)'">$/, 1]

    # The Forwarded Apache sends for `client`, its variables filled in.
    def forwarded(client)
        said = { "REMOTE_ADDR" => client, "REQUEST_SCHEME" => "https" }
        GUIDE[LINE, 1].gsub(/%\{\w+\}/) { said.fetch(it[2..-2]) }
    end

    def caller_for(forwarded, **headers)
        access(proxies: [PROXY]).caller_for(
            from(PROXY, "HTTP_FORWARDED" => forwarded, **headers)
        )
    end

    def test_the_client_is_the_caller
        assert_equal "lan:#{LAN}", caller_for(forwarded(LAN)).name
        assert_equal :refused, caller_for(forwarded(WAN)).verdict
    end

    # X-Forwarded-For as Apache adds it, after what the client sent.
    def test_apache_s_own_x_forwarded_for_agrees
        found = caller_for(forwarded(LAN),
                           "HTTP_X_FORWARDED_FOR" => "#{WAN}, #{LAN}")
        assert_equal "lan:#{LAN}", found.name
    end

    def test_the_scheme_is_the_client_s
        asked = Rack::Request.new(
            from(PROXY, "HTTP_FORWARDED" => forwarded(WAN))
        )
        assert_equal ["https", HOST], [asked.scheme, asked.host]
    end

    # Two Apaches, the second appending its hop as the guide has it,
    # each adding the X-Forwarded-For of its own caller.
    def behind_two(client, more = "")
        hop = GUIDE[APPENDED, 1].sub(/%\{\w+\}/, FIRST) + more
        from(PROXY, "HTTP_FORWARDED" => "#{forwarded(client)}, #{hop}",
                    "HTTP_X_FORWARDED_FOR" => "#{client}, #{FIRST}")
    end

    def test_a_second_proxy_hides_neither_the_client_nor_the_scheme
        gate = access(proxies: [PROXY, FIRST])
        assert_equal "lan:#{LAN}", gate.caller_for(behind_two(LAN)).name
        assert_equal :refused, gate.caller_for(behind_two(WAN)).verdict
        assert_equal "https", Rack::Request.new(behind_two(WAN)).scheme
    end

    # What the guide warns the second one of: its own scheme said, and
    # the first one's X-Forwarded-For removed.
    def test_a_second_proxy_saying_more_or_removing_hides_them
        env = behind_two(LAN, ";proto=http")
        assert_equal "http", Rack::Request.new(env).scheme
        env = behind_two(LAN).merge("HTTP_X_FORWARDED_FOR" => FIRST)
        found = access(proxies: [PROXY, FIRST]).caller_for(env)
        assert_equal :refused, found.verdict
    end

    # The danger as the guide gives it, its Host copied.
    def test_a_host_copied_would_write_the_caller
        host = GUIDE[/a `Host` of `(.+?)`/, 1]
        found = caller_for("#{forwarded(WAN)};host=#{host}")
        assert_equal "lan:192.0.2.9", found.name
    end
end
