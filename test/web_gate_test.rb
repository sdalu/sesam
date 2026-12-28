# frozen_string_literal: true

require "web_support"

# sesam's routes run the gate themselves (Request#run): a write from
# another origin's page refused, then the caller admitted unless the
# route is open to all, whether or not the application's before
# filter runs it too; and an application's route admitting again
# reads its caller once a request.
class WebGateTest < Minitest::Test
    include WebSupport

    # An application of the suite's settings with no before filter of
    # its own.
    def ungated = TestApp.plain(settings, @told, @profiles)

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

    # The application's filter and its own route both admit, on a
    # route of the application's (sesam's own are answered before the
    # application runs): the caller is read once.
    def test_the_gate_runs_once_a_request
        @app = TestApp.plain(settings, @told, @profiles) do
            TestApp.gate(self)
            get("/twice") do
                sesam.admit!
                sesam.answer({ who: sesam.who })
            end
        end
        reads = counted { call(:get, "/twice", peer: LAN) }
        assert_equal [200, 1], [last_response.status, reads],
                     "the caller is read once a request"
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
