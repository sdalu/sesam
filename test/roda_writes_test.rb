# frozen_string_literal: true

require "roda_support"

# What a request wrote through r.sesam of the application's own
# answer is written over it once every after hook ran: no hook drops
# it, one a hook makes reaches the answer, and an exception
# error_handler or a middleware answers takes every write with it;
# sesam's refusal takes none an after hook made past it; an answer
# Rack allows no entity header (1xx, 204, 304) gets none from them.
class RodaWritesTest < Minitest::Test
    include RodaSupport

    # A sign-in the tree made sets its cookie past an after hook
    # writing a Set-Cookie of its own.
    def test_a_sign_in_s_cookie_is_written_after_the_after_hooks
        klass = hooked { |answer| answer[1]["set-cookie"] = "pref=2" }
        got = call(klass, "POST", "/as", {}, peer: LAN)
        assert_equal [302, "pref=2", true], [got.status, *cookies(got)]
    end

    def test_a_sign_in_made_in_an_after_hook_sets_its_cookie
        klass = hooked do |_|
            request.sesam.sign_in("alice", how: "as", by: request.sesam.who)
        end
        got = call(klass, "GET", "/api", peer: LAN)
        assert_equal [200, nil, true], [got.status, *cookies(got)]
    end

    # An after hook raising past a sign-in of the tree's: none of the
    # request's writes reaches error_handler's answer.
    def test_an_after_hook_s_exception_drops_the_request_s_writes
        klass = app { plugin(:error_handler) { "handled #{it.class}" } }
        klass.plugin :hooks
        klass.after { |_| raise IOError, "after" }
        got = call(klass, "POST", "/as", {}, peer: LAN)
        assert_equal [500, "handled IOError", nil],
                     [got.status, got.body, got.headers["set-cookie"]]
    end

    # A middleware passing every request on, answering a 500 of its
    # own for an IOError raised behind it.
    class Rescuing
        def initialize(app) = @app = app

        def call(env)
            @app.call(env)
        rescue IOError
            [500, {}, ["rescued"]]
        end
    end

    # A sign-in the tree made before raising sets no cookie on the 500
    # a middleware answers for the exception.
    def test_a_middleware_s_500_past_an_exception_gets_no_write
        klass = app { use Rescuing }
        klass.route do |r|
            r.post("as") do
                r.sesam.sign_in("alice", how: "as", by: r.sesam.who)
                raise IOError, "past the sign-in"
            end
        end
        got = call(klass, "POST", "/as", {}, peer: LAN)
        assert_equal [500, "rescued", nil],
                     [got.status, got.body, got.headers["set-cookie"]]
    end

    # A sign-in an after hook makes past a refusal of the tree's sets
    # no cookie on sesam's refusal, behind a middleware as without.
    def test_a_refusal_gets_no_write_of_an_after_hook_s
        [app { use Rescuing }, app].each do |klass|
            klass.plugin :hooks
            klass.after do |_|
                request.sesam.sign_in("alice", how: "as", by: "after")
            end
            got = call(klass, "GET", "/secret", peer: LAN)
            assert_equal [403, "user_required", nil],
                         [*said(got), got.headers["set-cookie"]]
        end
    end

    # A 304 an after hook makes of an answer the tree rendered by
    # r.sesam (its Content-Type sesam's write) holds no entity header
    # once sesam's writes are applied: Rack::Lint refuses one.
    def test_a_not_modified_answer_gets_no_entity_header
        klass = hooked do |answer|
            answer[0] = 304
            answer[1].delete("content-type")
            answer[1].delete("content-length")
            answer[2] = []
        end
        got = call(klass, "GET", "/secret", "HTTP_COOKIE" => signed_in(klass))
        assert_equal [304, nil, nil],
                     [got.status, got.headers["content-type"],
                      got.headers["content-length"]]
    end

    private

    # The application, the block its after hook.
    def hooked(&)
        klass = app { plugin :hooks }
        klass.after(&)
        klass
    end

    # `got`'s Set-Cookie lines: a line not sesam's (nil if none), and
    # whether a session's is among them.
    def cookies(got)
        lines = Array(got.headers["set-cookie"]).flat_map { it.split("\n") }
        [lines.find { !it.start_with?("__Host-sesam_") },
         lines.any? { it.start_with?("__Host-sesam_session=") }]
    end
end
