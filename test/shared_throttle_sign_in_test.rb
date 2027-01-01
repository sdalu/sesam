# frozen_string_literal: true

require "web_support"
require "shared_throttle_support"

# Two processes' settings on one file: a sign-in tried on either is
# counted on both, and a right one forgets on both.
class SharedThrottleSignInTest < Minitest::Test
    include WebSupport

    def setup
        super
        @dir = Dir.mktmpdir
        @workers = Array.new(2) { worker }
    end

    def teardown
        FileUtils.remove_entry(@dir)
        super
    end

    def test_the_limit_is_one_for_both
        said = Array.new(6) { tried(it % 2, "not it at all") }
        assert_equal ([403] * 5) + [429], said
        assert_equal 429, tried(0, PASSWORD)
    end

    def test_a_right_one_forgets_for_both
        users.password!("alice", PASSWORD)
        4.times { tried(0, "not it at all") }
        assert_equal 200, tried(1, PASSWORD)
        assert_equal 403, tried(0, "not it at all")
        assert_equal 403, tried(0, "not it at all")
    end

    private

    def worker
        throttle = Sesam::SharedThrottle.new("#{@dir}/counts", window: 900)
        Sesam::Web::Endpoint.new(settings: settings(throttle:))
    end

    def tried(worker, password)
        env = Rack::MockRequest.env_for(
            "#{ORIGIN}/session/password",
            method: "POST", "CONTENT_TYPE" => "application/json",
            "REMOTE_ADDR" => WAN,
            input: JSON.generate({ name: "alice", password: })
        )
        @workers[worker].call(env).first
    end
end
