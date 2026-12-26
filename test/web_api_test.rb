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
                answer({ same: sesam_body.equal?(parsed_body),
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
            get("/ivars") { answer(instance_variables.grep(/sesam|caller/)) }
        end
        assert_equal 200, call(:get, "/ivars", peer: LAN)
        assert_equal [], reply["data"], "no ivar of sesam's on the app"
        assert_kind_of Sesam::Web::Request,
                       last_request.env["sesam.request"],
                       "the request is kept in env"
    end

    # An application's `who` of its own, defined after registering:
    # sesam's GET /session still names the caller as the gate admitted.
    def test_an_application_s_who_changes_no_route_of_sesam_s
        @app = build { define_method(:who) { "someone else" } }
        assert_equal 200, call(:get, "/session", peer: LAN)
        assert_equal "lan:#{LAN}", reply.dig("data", "name"),
                     "sesam's route calls the request, not the app's who"
    end

    # One defined before registering: refused at once, naming it.
    def test_registering_over_an_application_s_own_raises
        failed = assert_raises(Sesam::Error) do
            Class.new(Sinatra::Base) do
                helpers(Module.new { def who = "mine" })
                register Sesam::Web
            end
        end
        assert_match(/who/, failed.message, "register names the clash")
    end
end
