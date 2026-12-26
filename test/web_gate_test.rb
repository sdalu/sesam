# frozen_string_literal: true

require "web_support"

# sesam's routes run the gate themselves (Request#run): a write from
# another origin's page refused, then the caller admitted unless the
# route is open to all, whether or not the application's before
# filter runs it too, and once a request when it does.
class WebGateTest < Minitest::Test
    include WebSupport

    # An application of the suite's settings with no before filter of
    # its own.
    def ungated
        sesam = settings
        Class.new(Sinatra::Base) do
            register Sesam::Web
            set :sesam, sesam
            TestApp.settings(self)
        end
    end

    def test_a_route_of_sesam_s_admits_its_caller_itself
        @app = ungated
        status = call(:put, "/session/password", { password: PASSWORD })
        assert_equal [401, "sign_in_required"], [status, reply["code"]],
                     "a route of sesam's admits its caller itself"
    end

    def test_a_route_of_sesam_s_refuses_another_origin_itself
        @app = ungated
        users.password!("alice", PASSWORD)
        status = call(:post, "/session/password",
                      { name: "alice", password: PASSWORD },
                      "HTTP_SEC_FETCH_SITE" => "cross-site")
        assert_equal [403, "cross_origin"], [status, reply["code"]],
                     "a route of sesam's refuses another origin itself"
    end

    # Signing in is open: nobody is admitted to reach it.
    def test_an_open_route_admits_nobody
        @app = ungated
        users.password!("alice", PASSWORD)
        status = call(:post, "/session/password",
                      { name: "alice", password: PASSWORD })
        assert_equal 200, status, "an open route is reached unadmitted"
    end

    # The application's filter and sesam's route both ask: the caller
    # is read once.
    def test_the_gate_runs_once_a_request
        sesam = settings
        @app = Class.new(Sinatra::Base) do
            register Sesam::Web
            set :sesam, sesam
            TestApp.settings(self)
            TestApp.gate(self)
        end
        reads = counted { call(:get, "/session", peer: LAN) }
        assert_equal 1, reads, "the caller is read once a request"
    end

    private

    # Callers read (Access#caller_for) while the block runs, counted on
    # this thread alone.
    module Reads
        def caller_for(env)
            Thread.current[:sesam_reads] += 1 if Thread.current[:sesam_reads]
            super
        end
    end
    Sesam::Access.prepend(Reads)

    def counted
        Thread.current[:sesam_reads] = 0
        yield
        Thread.current[:sesam_reads]
    ensure
        Thread.current[:sesam_reads] = nil
    end
end
