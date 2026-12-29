# frozen_string_literal: true

require "three_fronts"

# A GET asking an upgrade (a WebSocket's handshake) is checked as a
# write is: a page of another origin opens one with the browser's
# cookie, or from the LAN with nothing, and writes through it after.
class UpgradeOriginTest < Minitest::Test
    include ThreeFronts

    WEBSOCKET = { "HTTP_UPGRADE" => "websocket",
                  "HTTP_CONNECTION" => "Upgrade" }.freeze
    FOREIGN = [{ "HTTP_ORIGIN" => "https://evil.example" },
               { "HTTP_SEC_FETCH_SITE" => "cross-site" },
               { "HTTP_SEC_FETCH_SITE" => "same-site" }].freeze

    # The application's route, and one of sesam's.
    PATHS = %w[/socket /session].freeze

    def test_an_upgrade_from_another_origin_is_refused
        each_path do |path, front|
            FOREIGN.each do |from|
                got = get(path, WEBSOCKET, from)
                assert_equal [403, "cross_origin"], said(got),
                             "#{front} #{path} #{from}"
            end
        end
        assert_empty @reached, "the application was reached"
    end

    # Connection is not asked for: a proxy rewrites it.
    def test_an_upgrade_with_no_connection_header_is_refused
        each_path do |path, front|
            got = get(path, { "HTTP_UPGRADE" => "websocket" }, FOREIGN.first)
            assert_equal [403, "cross_origin"], said(got), "#{front} #{path}"
        end
    end

    # A program sends neither header, one asking h2c among them.
    def test_an_upgrade_of_its_own_or_of_a_program_s_passes
        own = [{ "HTTP_ORIGIN" => ORIGIN },
               { "HTTP_SEC_FETCH_SITE" => "same-origin" }, {}]
        each_path do |path, front|
            own.product(%w[websocket h2c]).each do |from, protocol|
                got = get(path, { "HTTP_UPGRADE" => protocol }, from)
                assert_equal 200, got.status, "#{front} #{path} #{from}"
            end
        end
    end

    def test_a_get_asking_no_upgrade_passes_from_anywhere
        each_path do |path, front|
            [{}, { "HTTP_UPGRADE" => "" }].product(FOREIGN).each do |up, from|
                assert_equal 200, get(path, up, from).status, "#{front} #{path}"
            end
        end
    end

    # HTTP/2's WebSocket is a CONNECT, no GET: checked as a write.
    def test_a_connect_from_another_origin_is_refused
        each_path do |path, front|
            env = Rack::MockRequest.env_for(
                "https://#{HOST}#{path}",
                method: "CONNECT", "REMOTE_ADDR" => LAN, **FOREIGN.first
            )
            assert_equal 403, @app.call(env).first, "#{front} #{path}"
        end
    end

    private

    # The block given each path on each front, the application noting
    # a request reaching it (@reached).
    def each_path
        route = lambda do |*|
            @reached << :routed
            [200, {}, ["open"]]
        end
        on_fronts(route) { |front| PATHS.each { yield it, front } }
    end

    def get(path, *headers)
        call("GET", path, peer: LAN, **headers.reduce(&:merge))
    end
end
