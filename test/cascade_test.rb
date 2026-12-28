# frozen_string_literal: true

require "front_contract"
require "rack/builder"
require "rack/cascade"
require "sesam/web/rack_middleware"

# Two applications a Rack::Cascade tries in turn, behind one
# RackMiddleware: one dispatch, which keeps the cascade's fall-through.
# The first answers 404 for GET /second, the second signs its caller
# in and answers; each notes the Api it was handed.
class CascadeTest < Minitest::Test
    include FrontCalls

    def test_a_cascade_behind_one_front_falls_through_in_one_dispatch
        got = call("GET", "/second", peer: LAN)
        assert_equal [200, "second", SESSION],
                     [got.status, got.body, masked(got["set-cookie"].to_s)]
        assert_equal %i[first second], @reached.map(&:first)
        assert_same(*@reached.map(&:last))
    end

    # The second application: its caller signed in, then answered.
    def self.second(reached)
        lambda do |env|
            api = env.fetch(Sesam::Web::RackMiddleware::API)
            reached << [:second, api]
            api.sign_in("alice", how: "as", by: api.who)
            [200, { "content-type" => "text/plain" }, ["second"]]
        end
    end

    private

    def built(given, reached)
        first = lambda do |env|
            reached << [:first, env.fetch(Sesam::Web::RackMiddleware::API)]
            [404, {}, []]
        end
        Rack::Builder.new do
            use(Sesam::Web::RackMiddleware, settings: given)
            run Rack::Cascade.new([first, CascadeTest.second(reached)])
        end.to_app
    end
end
