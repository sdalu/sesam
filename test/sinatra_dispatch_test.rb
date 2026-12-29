# frozen_string_literal: true

require "front_rules"
require "sesam/web/sinatra_extension"

# A class registering sesam, whose parent registered it too: Sinatra
# runs two dispatches sesam takes part in (Refusing, prepended to
# each), the child's own call! between them, and only the outermost
# applies the request's writes, so that a header the child's call!
# sets past its parent's answer keeps the session its route signed in.
class SinatraDispatchTest < Minitest::Test
    include FrontCalls

    def test_a_child_s_call_past_its_parent_s_keeps_the_sign_in
        got = call("POST", "/signed", {}, peer: LAN)
        assert_equal [200, ["pref=1", SESSION]],
                     [got.status, masked(got.headers["set-cookie"])]
    end

    # The NotFound Sinatra raises itself, seen by both dispatches, is
    # the normal end of each: a filter's sign-in reaches the 404 of a
    # path no route matches, and of a pass to no later route.
    def test_a_path_no_route_matches_keeps_a_filter_s_sign_in
        got = call("GET", "/filtered/nowhere", peer: LAN)
        assert_equal [404, ["pref=1", SESSION]],
                     [got.status, masked(got.headers["set-cookie"])]
    end

    def test_a_pass_to_no_route_keeps_a_filter_s_sign_in
        got = call("GET", "/filtered/passed", peer: LAN)
        assert_equal [404, ["pref=1", SESSION]],
                     [got.status, masked(got.headers["set-cookie"])]
    end

    # Each of the two dispatches has the response close its body through
    # sesam's: defined once a response, with no warning of a method
    # redefined.
    def test_a_response_s_close_is_defined_once
        app
        was = $VERBOSE
        _, err = capture_io do
            $VERBOSE = true
            call("POST", "/signed", {}, peer: LAN)
        end
        assert_empty err
    ensure
        $VERBOSE = was
    end

    # The parent, sesam registered, in production's settings.
    def self.parent
        Class.new(Sinatra::Base) do
            register Sesam::Web::SinatraExtension
            set :host_authorization, { permitted_hosts: [] }
            set :show_exceptions, false
        end
    end

    # The child's call!, a cookie of its own set over its parent's
    # answer.
    module Decorating
        def call!(env)
            status, headers, body = super
            headers["set-cookie"] = "pref=1"
            [status, headers, body]
        end
    end

    # The child, sesam registered again, Decorating its call!.
    def self.child
        Class.new(parent) do
            register Sesam::Web::SinatraExtension
            include Decorating

            before("/filtered/*") { FrontRules.signed!(sesam) }
            get("/filtered/passed") { pass }

            post("/signed") do
                FrontRules.signed!(sesam)
                "ok"
            end
        end
    end

    private

    def built(given, _)
        Sesam::Web::SinatraExtension.bind(SinatraDispatchTest.child,
                                          settings: given)
    end
end
