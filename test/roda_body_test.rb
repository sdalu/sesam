# frozen_string_literal: true

require "roda_support"

# sesam's answer reaches the client as sesam made it whatever an after
# hook does to it: its body or a header String changed in place, it
# is kept whole; its body swapped for another, that other is closed.
class RodaBodyTest < Minitest::Test
    include RodaSupport

    def test_an_after_hook_replacing_sesam_s_body_array_reaches_nothing
        assert_kept { |body| body.replace(["changed"]) }
    end

    def test_an_after_hook_changing_a_string_of_sesam_s_body_reaches_nothing
        assert_kept { |body| body.each { it.replace("changed") } }
    end

    # A header String of sesam's changed in place: its Content-Length,
    # and the Set-Cookie of a sign-in.
    def test_an_after_hook_changing_a_header_string_reaches_nothing
        klass = hooked do |answer|
            answer[1].each_value { it.replace("3") unless it.frozen? }
        end
        got = call(klass, "GET", "/session", peer: LAN)
        assert_equal got.body.bytesize.to_s, got.headers["content-length"]
        assert_match(/\A__Host-sesam_session=/, signed_in(klass))
    end

    def test_a_body_an_after_hook_swaps_in_is_closed
        closed = []
        klass = hooked do |answer|
            answer[2] = Rack::BodyProxy.new(["other"]) { closed << true }
        end
        got = call(klass, "GET", "/session", peer: LAN)
        assert_equal 200, got.status
        refute_equal "other", got.body
        assert_equal [true], closed
    end

    # A body an after hook swaps in before raising a Refused is closed:
    # sesam's refusal is answered in its place, over sesam's answer or
    # the tree's.
    def test_a_body_swapped_in_before_a_refusal_is_closed
        closed = []
        klass = hooked do |answer|
            answer[2] = Rack::BodyProxy.new(["other"]) { closed << true }
            request.sesam.user!
        end
        %w[/session /api].each do |path|
            got = call(klass, "GET", path, peer: LAN)
            assert_equal [403, "user_required"], said(got)
        end
        assert_equal [true, true], closed
    end

    # A subclass configured again, its after hook its own, holds Gated
    # twice: the hook is given the answer sesam threw, never the one
    # kept whole, which reaches the client as without the hook.
    def test_a_subclass_configured_again_keeps_sesam_s_answer_whole
        expected = call(app, "GET", "/session", peer: LAN).body
        closed = []
        child = reconfigured(&rewriting(closed))
        got = call(child, "GET", "/session", peer: LAN)
        assert_equal [200, "no-store", expected, [true]],
                     [got.status, got.headers["cache-control"], got.body,
                      closed]
    end

    private

    # GET /session answered alike with an after hook given its body
    # (the block) as without.
    def assert_kept(&change)
        expected = call(app, "GET", "/session", peer: LAN).body
        got = call(hooked { change.call(it[2]) }, "GET", "/session", peer: LAN)
        assert_equal [200, expected], [got.status, got.body]
    end

    # An after hook writing a cache policy over an answer, changing
    # each String of its body, then swapping it for another, whose
    # closing it writes down in `closed`.
    def rewriting(closed)
        proc do |answer|
            answer[1]["cache-control"] = "public"
            answer[2].map! { "changed" } if answer[2].is_a?(Array)
            answer[2] = Rack::BodyProxy.new(["other"]) { closed << true }
        end
    end

    # A subclass of the application configured again, the block its
    # own after hook.
    def reconfigured(&)
        child = Class.new(app)
        child.plugin :hooks
        configured(child)
        child.after(&)
        child
    end

    # The application, the block its after hook.
    def hooked(&)
        klass = app
        klass.plugin :hooks
        klass.after(&)
        klass
    end
end
