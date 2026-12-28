# frozen_string_literal: true

require "roda_support"

# What a request wrote through r.sesam of the application's own
# answer is written over it once every after hook ran: no hook drops
# it, one a hook makes reaches the answer, and an exception
# error_handler answers takes every write with it.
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
        [lines.find { !it.start_with?("sesam_") },
         lines.any? { it.start_with?("sesam_session=") }]
    end
end
