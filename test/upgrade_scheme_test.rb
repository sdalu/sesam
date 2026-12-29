# frozen_string_literal: true

require "three_fronts"

# A browser that sends no Sec-Fetch-Site on a WebSocket's handshake
# (Chrome) is known by Origin alone, which names the page's scheme:
# compared with the one the request came by, ws read as http and wss as
# https, whether the server or a proxy says it so. No passkey is
# configured, whose origin would pass whatever the scheme.
class UpgradeSchemeTest < Minitest::Test
    include ThreeFronts

    PLAIN = "http://#{HOST}".freeze
    PASSWORDS = { passkey: nil, sign_in: %w[password],
                  invitation: { sessions: :end } }.freeze

    # How a scheme reaches Rack: the server's own, or a proxy's word.
    TOLD = %w[rack.url_scheme HTTP_X_FORWARDED_PROTO].freeze

    def test_the_application_s_own_page_passes_at_a_websocket_s_scheme
        each_told({ "https" => ORIGIN, "wss" => ORIGIN,
                    "http" => PLAIN, "ws" => PLAIN }) do |got, said|
            assert_equal 200, got.status, said
        end
    end

    def test_a_page_of_the_other_scheme_is_refused
        each_told({ "wss" => PLAIN, "ws" => ORIGIN }) do |got, said|
            assert_equal [403, "cross_origin"], said(got), said
        end
    end

    # A proxy ending TLS and saying no scheme: the request reads as
    # http, the page as https.
    def test_an_https_page_behind_a_proxy_telling_no_scheme_is_refused
        on_fronts(->(*) { [200, {}, ["open"]] }, **PASSWORDS) do |front|
            got = handshake(ORIGIN, {})
            assert_equal [403, "cross_origin"], said(got), front
        end
    end

    private

    # The block given the answer to each handshake: from the page of
    # `origins` for each scheme, told each way, on each front.
    def each_told(origins)
        on_fronts(->(*) { [200, {}, ["open"]] }, **PASSWORDS) do |front|
            origins.to_a.product(TOLD).each do |(scheme, origin), told|
                yield handshake(origin, { told => scheme }),
                      "#{front} #{told} #{scheme} #{origin}"
            end
        end
    end

    def handshake(origin, told)
        call("GET", "/socket", peer: LAN, "HTTP_HOST" => HOST,
                               "HTTPS" => "off", "rack.url_scheme" => "http",
                               "HTTP_UPGRADE" => "websocket",
                               "HTTP_ORIGIN" => origin, **told)
    end
end
