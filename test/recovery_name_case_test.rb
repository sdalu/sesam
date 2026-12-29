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

    def test_a_name_is_counted_for_an_address_whatever_its_case
        3.times { ask("alice", WAN) }
        assert_not_mailed_again(WAN, 3)
    end

    def test_a_name_is_counted_for_all_whatever_its_case
        30.times { ask("alice", "198.51.100.#{it}") }
        assert_not_mailed_again(WAN, 30)
    end

    private

    # alice named "ALICE" by the application, asked for by `peer`.
    def assert_not_mailed_again(peer, times)
        ask("alice@example.org", peer)
        assert_equal times, @told.count { it.first == :invited },
                     "a name in another case was mailed"
    end

    def ask(who, peer)
        call(:post, "/session/recover", { who: }, peer:)
        @told.each { users.accept_invitation(it.last) if it.first == :invited }
    end
end
