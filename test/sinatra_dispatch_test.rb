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
