# frozen_string_literal: true

require "web_support"

# An error block of the application's (not_found, error) answers
# through the request's Api as a route does: what it writes reaches
# its answer (SinatraExtension::Mounted), and what the request wrote
# before the exception does not.
class SinatraErrorBlocksTest < Minitest::Test
    include WebSupport

    # Production's: an exception handled by Sinatra, its error blocks.
    def setup
        super
        app.set :show_exceptions, false
        app.set :raise_errors, false
    end

    def test_a_not_found_block_answers_through_the_api
        app.not_found { sesam.answer({ found: false }) }
        assert_equal 404, call(:get, "/nowhere", peer: LAN)
        assert_equal "application/json", last_response.content_type
        assert_equal({ "found" => false }, reply["data"])
    end

    def test_an_error_block_answers_through_the_api
        app.get("/broken") { raise IOError }
        app.error(IOError) { sesam.answer({ broken: true }) }
        assert_equal 500, call(:get, "/broken", peer: LAN)
        assert_equal "application/json", last_response.content_type
        assert_equal({ "broken" => true }, reply["data"])
    end

    def test_a_sign_in_in_an_error_block_sets_its_cookie
        app.not_found do
            sesam.sign_in("alice", how: "as", by: sesam.who)
            sesam.answer({})
        end
        assert_equal 404, call(:get, "/nowhere", peer: LAN)
        assert_match(/\Asesam_session=/, last_response.headers["set-cookie"])
    end

    # The route's sign-in, made before it raised, is not the error
    # block's answer.
    def test_the_route_s_writes_before_the_exception_are_dropped
        app.get("/broken") do
            sesam.sign_in("alice", how: "as", by: sesam.who)
            raise IOError
        end
        app.error(IOError) { sesam.answer({}) }
        assert_equal 500, call(:get, "/broken", peer: LAN)
        assert_nil last_response.headers["set-cookie"], "the route's cookie"
    end
end
