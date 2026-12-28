# frozen_string_literal: true

require "rack/cascade"

require "rack_support"

# sesam's Rack front among other Rack applications: a public one
# mounted outside it served unadmitted; two of them on one env (a
# nested mount, Rack::Cascade) each admitting by its own Settings and
# handing its own Api; and a configuration sesam cannot serve refused
# when the stack is built.
class RackMountsTest < Minitest::Test
    include RackSupport

    def test_a_public_application_mounted_outside_is_not_admitted
        open = ->(_) { [200, { "content-type" => "text/plain" }, ["open"]] }
        @app = beside(open, built(settings, downstream))
        got = call("GET", "/public")
        assert_equal [200, "open"], [got.status, got.body]
        assert_equal 401, call("GET", "/secret").status
    end

    # A RackMiddleware behind another's application (a nested mount)
    # admits by its own Settings and hands its own Api, and the outer
    # application finds its own again once the inner answered.
    def test_a_nested_middleware_keeps_its_own_api
        @app = built(settings, nesting(built(settings(app: "inner"),
                                             downstream)))
        call("GET", "/who", peer: LAN)
        inner_api, outer_kept = @reached
        assert_equal "inner", inner_api.settings.app
        assert outer_kept, "the outer application lost its own Api"
    end

    # Rack::Cascade hands one env to each: the second admits by its own
    # Settings (the LAN untrusted there), not by the first's admission.
    def test_a_cascade_admits_at_each_middleware
        lost = ->(_) { [404, { "content-type" => "text/plain" }, ["no"]] }
        @app = Rack::Cascade.new(
            [built(settings, lost), built(settings(lan: []), downstream)]
        )
        got = call("GET", "/who", peer: LAN)
        assert_equal [401, "sign_in_required"], said(got)
    end

    def test_a_configuration_sesam_cannot_serve_is_refused_at_build
        error = assert_raises(Sesam::Web::BindError) do
            built("settings", downstream)
        end
        assert_match(/settings: is a Sesam::Settings/, error.message)
    end

    def test_a_middleware_given_no_settings_is_refused_at_build
        middleware = Sesam::Web::RackMiddleware
        assert_raises(ArgumentError, "built with no settings") do
            Rack::Builder.new do
                use middleware
                run ->(_) {}
            end.to_app
        end
    end

    private

    # `open` mounted at /public, outside sesam, and `gated` (an
    # application behind its RackMiddleware) at every other path.
    def beside(open, gated)
        Rack::Builder.new do
            map("/public") { run open }
            map("/") { run gated }
        end
    end

    # An application calling `inner`, then recording whether its env
    # holds its own Api again.
    def nesting(inner)
        lambda do |env|
            mine = env.fetch(Sesam::Web::RackMiddleware::API)
            answer = inner.call(env)
            @reached << env.fetch(Sesam::Web::RackMiddleware::API).equal?(mine)
            answer
        end
    end
end
