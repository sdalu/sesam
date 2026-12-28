# frozen_string_literal: true

require "roda_support"

# sesam's answer reaches the client as sesam made it whatever an after
# hook does to its body: changed in place, the Array or a String of
# it, it is kept whole; swapped for another, that other is closed.
class RodaBodyTest < Minitest::Test
    include RodaSupport

    def test_an_after_hook_replacing_sesam_s_body_array_reaches_nothing
        assert_kept { |body| body.replace(["changed"]) }
    end

    def test_an_after_hook_changing_a_string_of_sesam_s_body_reaches_nothing
        assert_kept { |body| body.each { it.replace("changed") } }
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

    private

    # GET /session answered alike with an after hook given its body
    # (the block) as without.
    def assert_kept(&change)
        expected = call(app, "GET", "/session", peer: LAN).body
        got = call(hooked { change.call(it[2]) }, "GET", "/session", peer: LAN)
        assert_equal [200, expected], [got.status, got.body]
    end

    # The application, the block its after hook.
    def hooked(&)
        klass = app
        klass.plugin :hooks
        klass.after(&)
        klass
    end
end
