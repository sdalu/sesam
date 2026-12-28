# frozen_string_literal: true

require "web_support"

# sesam's routes are mounted in front of a Sinatra application
# (SinatraExtension::Mounted): the Endpoint answers them, no filter of
# the application's runs around them, a HEAD is answered as its GET
# with no body, and every other request is the application's.
class SinatraMountedTest < Minitest::Test
    include WebSupport

    def test_no_filter_of_the_application_s_runs_around_sesam_s_routes
        ran = []
        app.before { ran << :before }
        app.after { ran << :after }
        assert_equal 200, call(:get, "/session", peer: LAN)
        assert_empty ran, "a filter ran around one of sesam's routes"
        assert_equal 200, call(:get, "/secret", peer: LAN)
        assert_equal %i[before after], ran
    end

    def test_a_head_is_answered_as_its_get_with_no_body
        assert_equal 200, call(:head, "/session", peer: LAN)
        assert_empty last_response.body
        assert_equal "no-store", last_response.headers["Cache-Control"]
    end
end
