# frozen_string_literal: true

require "test_helper"

require "sesam/passkey"

# An origin no ceremony could work at is refused where it is configured,
# always a Passkey::Error, whose message says what to write instead.
class PasskeyOriginTest < Minitest::Test
    Passkey = Sesam::Passkey

    # What the message must say, and the origins it is said of.
    REFUSED = {
        "host name" => %w[https://192.0.2.10 https://192.0.2.10:8443
                          https://127.0.0.1 http://127.0.0.1:4567
                          https://[::1]:8443 https://0x7f.1 https://10],
        "no user, path, query" => %w[https://user@app.example.org
                                     https://app.example.org?x=1
                                     https://app.example.org#x
                                     http://app.example.org null],
        "from 1 to 65535" => %w[https://app.example.org:08443
                                https://app.example.org:0
                                https://app.example.org:65536
                                https://app.example.org:
                                https://app.example.org:x],
        "DNS name" => ["https://*.example.org",
                       "https://%61pp.example.org", "https://a;b",
                       "https://app.example.org\\x", "https://-a.example.org",
                       "https://a..example.org", "https://a b.example.org",
                       "https://#{"a" * 64}.example.org"],
        "punycode" => %w[https://münchen.example https://MÜNCHEN.example]
    }.freeze

    REFUSED.each do |said, origins|
        origins.each do |origin|
            define_method(:"test_#{origin}_is_refused") do
                error = assert_raises(Passkey::Error) { Passkey.new(origin) }
                assert_includes error.message, said
                assert_includes error.message, origin.inspect
            end
        end
    end

    def test_an_origin_a_browser_writes_is_kept
        %w[https://app.example.org https://app.example.org:8443
           https://app.example.org:65535 https://xn--mnchen-3ya.example
           https://4u.example.org https://intranet https://localhost
           https://app_x.example.org https://_a.example.org
           http://localhost http://localhost:4567].each do |origin|
            assert_equal origin, Passkey.new(origin).origin
        end
    end
end
