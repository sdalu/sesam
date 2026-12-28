# frozen_string_literal: true

require "web_support"

# The links mailed a name are counted for the user whatever case the
# application names them in: one naming them otherwise than their
# login does not open three more a window. Each link is spent before
# the next ask, since none is made over one still open.
class RecoveryNameCaseTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { recovery: {} }
        hooks.define_method(:named) { |_ctx, _text| "ALICE" }
        hooks.define_method(:reachable?) { |_ctx, _name| true }
    end

    def test_a_name_is_counted_whatever_its_case
        3.times { ask("alice", "198.51.100.#{it}") }
        ask("alice@example.org", "198.51.100.9")
        assert_equal 3, @told.count { it.first == :invited },
                     "a name in another case was mailed"
    end

    private

    def ask(who, peer)
        call(:post, "/session/recover", { who: }, peer:)
        @told.each { users.accept_invitation(it.last) if it.first == :invited }
    end
end
