# frozen_string_literal: true

require "web_support"

# A refusal sesam makes raises its own Refused, whatever the
# application defines: an application's `refuse` that returns instead
# of raising lets no refused caller through, at the gate or on
# sesam's routes.
class RefusedOwnTest < Minitest::Test
    include WebSupport

    # The application's own refuse, returning: sesam never calls it.
    def app
        @app ||= TestApp.build(settings, @told, @profiles).tap do |built|
            built.helpers(Module.new { def refuse(*) = nil })
        end
    end

    def test_the_gate_still_refuses
        assert_equal 401, call(:get, "/secret"),
                     "a refused caller passed the gate"
        assert_equal "sign_in_required", reply["code"]
    end

    def test_a_route_of_sesam_s_still_refuses
        users.password!("alice", PASSWORD)
        assert_refusal 403, "sign_in_refused",
                       call(:post, "/session/password",
                            { name: "alice", password: "wrong one" }),
                       "a wrong password signed in"
        assert_nil last_response.headers["Set-Cookie"]
    end
end
