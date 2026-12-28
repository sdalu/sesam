# frozen_string_literal: true

require "web_support"

# An error block of the application's (not_found, error) answers
# through the request's Api as a route does: what it writes reaches
# its answer (SinatraExtension::Dispatch), and what the request wrote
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

    # An error block raising past its sign-in answers no session: the
    # 500 a middleware of the class's makes of its exception carries
    # none of the block's writes.
    def test_an_error_block_raising_past_a_sign_in_sets_no_session
        app.use Rescuing
        app.get("/broken") { raise IOError }
        app.error(IOError, &SIGNING_IN_RAISING)
        assert_equal [500, "text/plain", nil], broken
        assert_equal "rescued", last_response.body
    end

    # An after filter raising past its sign-in once an error block
    # answered (Sinatra ignores that exception) answers no session; the
    # error block's own writes (its Content-Type) still reach its 500.
    def test_an_after_filter_raising_during_error_handling_sets_no_session
        app.get("/broken") { raise IOError }
        app.error(IOError) { sesam.answer({ broken: true }) }
        app.after("/broken", &SIGNING_IN_RAISING)
        assert_equal [500, "application/json", nil], broken
    end

    # A step of the application's signing its caller in, then raising.
    SIGNING_IN_RAISING = proc do
        sesam.sign_in("alice", how: "as", by: sesam.who)
        raise ArgumentError
    end

    private

    # GET /broken's status, Content-Type and Set-Cookie.
    def broken
        [call(:get, "/broken", peer: LAN), last_response.content_type,
         last_response.headers["set-cookie"]]
    end

    # A middleware of the class's answering an exception that reaches
    # it with a 500 of its own.
    class Rescuing
        def initialize(app)
            @app = app
        end

        def call(env)
            @app.call(env)
        rescue StandardError
            [500, { "content-type" => "text/plain" }, ["rescued"]]
        end
    end
end
