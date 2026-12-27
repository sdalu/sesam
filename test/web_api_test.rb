# frozen_string_literal: true

require "web_support"

# What an application calls of sesam (Web::Api), each a delegator to
# the request's Web::Request, which sesam's own routes call directly:
# the application's methods are its own, and never change a route of
# sesam's.
class WebApiTest < Minitest::Test
    include WebSupport

    # An application of the suite's settings, its routes added by the
    # block, the gate run as TestApp runs it.
    def build(&)
        sesam = settings
        Class.new(Sinatra::Base) do
            register Sesam::Web
            set :sesam, sesam
            TestApp.settings(self)
            TestApp.gate(self)
            class_eval(&)
        end
    end

    def test_sesam_body_is_the_body_read_once
        @app = build do
            post("/body") do
                sesam_answer({ same: sesam_body.equal?(sesam_body),
                               body: sesam_body })
            end
        end
        assert_equal 200, call(:post, "/body", { a: 1 }, peer: LAN)
        assert_equal({ "same" => true, "body" => { "a" => 1 } },
                     reply["data"], "sesam_body is the body parsed once")
    end

    # The request is kept in the env, not in the application's own
    # instance variables, which are the application's.
    def test_the_request_lives_in_the_env
        @app = build do
            get("/ivars") do
                sesam_answer(instance_variables.grep(/sesam|caller/))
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

    # An application's `sesam_who` of its own, defined after registering:
    # sesam's GET /session still names the caller as the gate admitted.
    def test_an_application_s_who_changes_no_route_of_sesam_s
        @app = build { define_method(:sesam_who) { "someone else" } }
        assert_equal 200, call(:get, "/session", peer: LAN)
        assert_equal "lan:#{LAN}", reply.dig("data", "name"),
                     "sesam's route calls the request, not the app's sesam_who"
    end

    # One defined before registering: refused at once, naming it.
    def test_registering_over_an_application_s_own_raises
        failed = assert_raises(Sesam::Error) do
            Class.new(Sinatra::Base) do
                helpers(Module.new { def sesam_who = "mine" })
                register Sesam::Web
            end
        end
        assert_match(/sesam_who/, failed.message, "register names the clash")
    end

    # A private one too: sesam's own private name (sesam_request) would
    # be the application's in its own routes.
    def test_registering_over_an_application_s_private_one_raises
        own = Module.new { def sesam_request = :mine }
        own.send(:private, :sesam_request)
        failed = assert_raises(Sesam::Error) do
            Class.new(Sinatra::Base) do
                helpers own
                register Sesam::Web
            end
        end
        assert_match(/sesam_request/, failed.message,
                     "register names a private clash")
    end

    # What registering adds to the application's instances, public or
    # private: Api's and Hooks', and nothing else (Replies is declared).
    SURFACE = %i[
        sesam_admit! sesam_same_origin! sesam_open? sesam_who sesam_caller
        sesam_sign_in
        sesam_user! sesam_fresh! sesam_confirm! sesam_link sesam_token
        sesam_spend! sesam_tell sesam_refuse sesam_body sesam_answer
        sesam_request
        sesam_changed sesam_notify sesam_second_by sesam_confirm_by
        sesam_send_code sesam_profile sesam_named sesam_reachable?
        sesam_send_invitation sesam_recovery_asked
    ].freeze

    def test_register_adds_exactly_sesam_s_methods
        bare = Class.new(Sinatra::Base)
        app = Class.new(Sinatra::Base) { register Sesam::Web }
        added = methods_of(app) - methods_of(bare)
        assert_equal SURFACE.sort, added.sort,
                     "register adds exactly Api and Hooks"
    end

    private

    def methods_of(app) = app.instance_methods + app.private_instance_methods
end
