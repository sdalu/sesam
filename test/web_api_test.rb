# frozen_string_literal: true

require "web_support"

# What an application calls of sesam (Web::Api, `sesam` in a Sinatra
# route), each a delegator to the request's Web::Request, which sesam's
# own routes call directly: the application's methods are its own, and
# never change a route of sesam's.
class WebApiTest < Minitest::Test
    include WebSupport

    # An application of the suite's settings, its routes added by the
    # block, the gate run as TestApp runs it.
    def build(&)
        TestApp.plain(settings, @told, @profiles) do
            TestApp.gate(self)
            class_eval(&)
        end
    end

    def test_sesam_body_is_the_body_read_once
        @app = build do
            post("/body") do
                sesam.answer({ same: sesam.body.equal?(sesam.body),
                               body: sesam.body })
            end
        end
        assert_equal 200, call(:post, "/body", { a: 1 }, peer: LAN)
        assert_equal({ "same" => true, "body" => { "a" => 1 } },
                     reply["data"], "sesam.body is the body parsed once")
    end

    # The request is kept in the env, not in the application's own
    # instance variables, which are the application's.
    def test_the_request_lives_in_the_env
        @app = build do
            get("/ivars") do
                sesam.answer(instance_variables.grep(/sesam|caller/))
            end
        end
        assert_equal 200, call(:get, "/ivars", peer: LAN)
        assert_equal [], reply["data"], "no ivar of sesam's on the app"
        assert_kept_in_env
    end

    # The env's Requests, one an application instance: here one.
    def assert_kept_in_env
        kept = last_request.env["sesam.request"].values
        assert_equal 1, kept.size, "one Request for the one application"
        assert_kind_of Sesam::Web::Request, kept.first,
                       "the request is kept in env"
    end

    # What registering adds to the application's instances, public or
    # private: the helper `sesam`, and nothing else (the hooks and the
    # renderer are objects of their own, Hooks and Replies).
    def test_register_adds_exactly_sesam
        bare = Class.new(Sinatra::Base)
        app = Class.new(Sinatra::Base) { register Sesam::Web::SinatraExtension }
        assert_equal %i[sesam], methods_of(app) - methods_of(bare)
    end

    # What the Api answers, and nothing else.
    SURFACE = %i[
        settings admit! same_origin! open? who caller sign_in user! fresh!
        confirm! link token spend! tell refuse body answer
    ].freeze

    def test_the_api_is_exactly_sesam_s_operations
        assert_equal SURFACE.sort,
                     Sesam::Web::Api.public_instance_methods(false).sort
    end

    private

    def methods_of(app) = app.instance_methods + app.private_instance_methods
end
