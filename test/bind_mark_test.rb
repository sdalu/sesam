# frozen_string_literal: true

require "web_support"

# An application sesam did not bind with the Settings it holds serves
# nothing of sesam's: its routes and its helpers fail (Sesam::Error,
# a 500), so that one run without Sesam::Web.bind, or whose settings
# changed after, is never served unchecked. Bound, it is the class
# itself, and bound again it gains no route nor middleware.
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

    def test_settings_changed_after_binding_serve_nothing
        @app = Sesam::Web.bind(built)
        @app.set :sesam, settings
        failed = assert_raises(Sesam::Web::BindError) { session_read }
        assert_match(/not bound/, failed.message, "refused for another reason")
        Sesam::Web.bind(@app)
        assert_equal 200, session_read.status, "bound again, still refused"
    end

    def test_a_subclass_of_a_bound_application_is_not_bound
        @app = Class.new(Sesam::Web.bind(built))
        assert_raises(Sesam::Web::BindError) { session_read }
        assert_raises(Sesam::Web::BindError) { bare_read }
    end

    def test_binding_is_the_application_itself
        @app = built
        assert_same @app, Sesam::Web.bind(@app)
        assert_equal 200, session_read.status
    end

    def test_binding_again_adds_nothing
        bound = Sesam::Web.bind(built)
        routes = bound.routes.transform_values(&:size)
        middleware = bound.middleware.size
        assert_same bound, Sesam::Web.bind(bound)
        assert_equal routes, bound.routes.transform_values(&:size)
        assert_equal middleware, bound.middleware.size
    end

    private

    # An application with no before filter, so that a request reaches
    # its route (sesam's, or its own calling a sesam helper) and nothing
    # else raises first.
    def built
        @built ||= Class.new(Sinatra::Base).tap do |app|
            app.register Sesam::Web
            app.set :sesam, settings
            TestApp.settings(app)
            TestApp.hooks(app, app.sesam, @told, @profiles)
            app.get("/bare") { sesam_answer({ who: sesam_who }) }
        end
    end

    def lan = from(LAN)

    def bare_read = get("https://#{HOST}/bare", nil, lan)

    def session_read = get("https://#{HOST}/session", nil, lan)
end
