# frozen_string_literal: true

require "web_support"

# The links mailed a name are counted for the user whatever case the
# application names them in: one naming them otherwise than their
# login does not open three more a window.
class RecoveryNameCaseTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { recovery: true }
        app.define_method(:sesam_named) { |_text| "ALICE" }
        app.define_method(:sesam_reachable?) { |_name| true }
    end

    def test_a_name_is_counted_whatever_its_case
        3.times { ask("alice", "198.51.100.#{it}") }
        ask("alice@example.org", "198.51.100.9")
        assert_equal 3, @told.count { it.first == :invited },
                     "a name in another case was mailed"
    end

    private

    def ask(who, peer) = call(:post, "/session/recover", { who: }, peer:)
end
