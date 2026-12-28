# frozen_string_literal: true

require "rack/cascade"

require "rack_support"

# sesam's Rack front among other Rack applications: a public one
# mounted outside it served unadmitted; two of them on one env (a
# nested mount, Rack::Cascade) an AnswerError, a request being
# dispatched once, through one front; and a configuration sesam cannot
# serve refused when the stack is built.
class RackMountsTest < Minitest::Test
    include RackSupport

    def test_a_public_application_mounted_outside_is_not_admitted
        open = ->(_) { [200, { "content-type" => "text/plain" }, ["open"]] }
        @app = beside(open, built(settings, downstream))
        got = call("GET", "/public")
        assert_equal [200, "open"], [got.status, got.body]
        assert_equal 401, call("GET", "/secret").status
    end

    # A RackMiddleware behind another's application (a nested mount) is
    # a second front of the request: an AnswerError before the inner
    # application runs.
    def test_a_nested_middleware_is_an_answer_error
        @app = built(settings, nesting(built(settings(app: "inner"),
                                             downstream)))
        assert_raises(Sesam::Web::AnswerError) do
            call("GET", "/who", peer: LAN)
        end
        assert_empty @reached
    end

    # Rack::Cascade hands one env to each: the second front is an
    # AnswerError before its application runs.
    def test_a_cascade_of_two_middlewares_is_an_answer_error
        lost = ->(_) { [404, { "content-type" => "text/plain" }, ["no"]] }
        @app = Rack::Cascade.new(
            [built(settings, lost), built(settings(lan: []), downstream)]
        )
        assert_raises(Sesam::Web::AnswerError) do
            call("GET", "/who", peer: LAN)
        end
        assert_empty @reached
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

    # An application calling `inner`.
    def nesting(inner) = ->(env) { inner.call(env) }
end
