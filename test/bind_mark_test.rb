# frozen_string_literal: true

require "web_support"

# An application no Endpoint is published on serves nothing of sesam's:
# its routes and its helper fail (Sesam::Error, a 500), so that one run
# without SinatraExtension.bind is never served unchecked. Bound, it is
# the class itself, served by an Endpoint frozen with what it checked,
# and bound again it gains no route nor middleware.
class BindMarkTest < Minitest::Test
    include WebSupport

    def test_an_application_never_bound_serves_no_route_of_sesam_s
        @app = built
        failed = assert_raises(Sesam::Web::BindError) { session_read }
        assert_match(/not bound/, failed.message)
    end

    def test_an_application_never_bound_serves_no_helper
        @app = built
        failed = assert_raises(Sesam::Web::BindError) { bare_read }
        assert_match(/not bound/, failed.message)
    end

    # What a request is served with is what the Endpoint checked, never
    # read again from a setting that might answer otherwise.
    def test_the_endpoint_is_frozen_with_what_it_checked
        endpoint = Sesam::Web::SinatraExtension.endpoint(bind(built))
        assert_predicate endpoint, :frozen?
        assert_predicate endpoint.hooks, :frozen?
        assert_predicate endpoint.replies, :frozen?
    end

    def test_binding_again_publishes_the_new_endpoint
        bound = bind(built)
        first = Sesam::Web::SinatraExtension.endpoint(bound)
        bind(bound)
        refute_same first, Sesam::Web::SinatraExtension.endpoint(bound)
    end

    def test_a_subclass_of_a_bound_application_is_not_bound
        @app = Class.new(bind(built))
        assert_raises(Sesam::Web::BindError) { session_read }
        assert_raises(Sesam::Web::BindError) { bare_read }
    end

    def test_binding_is_the_application_itself
        @app = built
        assert_same @app, bind(@app)
        assert_equal 200, session_read.status
    end

    def test_binding_again_adds_nothing
        bound = bind(built)
        routes = bound.routes.transform_values(&:size)
        middleware = bound.middleware.size
        assert_same bound, bind(bound)
        assert_equal routes, bound.routes.transform_values(&:size)
        assert_equal middleware, bound.middleware.size
    end

    private

    # An application with no before filter, so that a request reaches
    # its route (sesam's, or its own calling a sesam helper) and nothing
    # else raises first.
    def built
        @built ||= Class.new(Sinatra::Base).tap do |app|
            app.register Sesam::Web::SinatraExtension
            TestApp.settings(app)
            app.get("/bare") { sesam.answer({ who: sesam.who }) }
        end
    end

    def bind(klass)
        Sesam::Web::SinatraExtension.bind(
            klass, settings:, hooks: TestApp.hooks(settings, @told,
                                                   @profiles).new
        )
    end

    def lan = from(LAN)

    def bare_read = get("https://#{HOST}/bare", nil, lan)

    def session_read = get("https://#{HOST}/session", nil, lan)
end
