# frozen_string_literal: true

require "three_fronts"

# A server may tell the upgrade a GET asks in Rack 3's rack.protocol
# (an Array: HTTP/1's Upgrade, HTTP/2's :protocol) and not in
# HTTP_UPGRADE: checked as a write all the same.
class UpgradeProtocolTest < Minitest::Test
    include ThreeFronts

    FOREIGN = [{ "HTTP_ORIGIN" => "https://evil.example" },
               { "HTTP_SEC_FETCH_SITE" => "cross-site" }].freeze
    PATHS = %w[/socket /session].freeze

    def test_a_protocol_asked_from_another_origin_is_refused
        each_path do |path, front|
            FOREIGN.each do |from|
                got = asking(path, ["websocket"], from)
                assert_equal [403, "cross_origin"], said(got),
                             "#{front} #{path} #{from}"
            end
        end
        assert_empty @reached, "the application was reached"
    end

    def test_a_protocol_asked_by_its_own_page_or_a_program_passes
        each_path do |path, front|
            [{ "HTTP_ORIGIN" => ORIGIN }, {}].each do |from|
                got = asking(path, ["websocket"], from)
                assert_equal 200, got.status, "#{front} #{path} #{from}"
            end
        end
    end

    def test_no_protocol_asked_passes_from_anywhere
        each_path do |path, front|
            got = asking(path, [], FOREIGN.first)
            assert_equal 200, got.status, "#{front} #{path}"
        end
    end

    # A String is no value of Rack's, which Rack::Lint refuses: a server
    # giving one opens nothing.
    def test_a_protocol_given_as_a_string_is_refused_too
        each_path do |path, front|
            env = Rack::MockRequest.env_for(
                "https://#{HOST}#{path}",
                "REMOTE_ADDR" => LAN, "rack.protocol" => "websocket",
                **FOREIGN.first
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

    def asking(path, protocols, from)
        call("GET", path, peer: LAN, "rack.protocol" => protocols, **from)
    end
end
