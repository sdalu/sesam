# frozen_string_literal: true

require "web_support"

# A link whose invitation the application rolled back (store.rollback!
# in sesam_recovery_asked) is handed over to no one: nothing was kept,
# and a token for no invitation would mail a link that opens nothing.
# Nor is the ask counted by name: the counts by name move only where a
# link is made.
class RecoveryRolledBackTest < Minitest::Test
    include WebSupport

    def setup
        super
        @profiles["alice"] = { email: "alice@example.org" }
    end

    def test_a_rolled_back_invitation_is_not_handed_over
        @given = { recovery: {} }
        app.define_method(:sesam_recovery_asked) do |_name, store|
            store.rollback!
        end
        assert_equal 202, call(:post, "/session/recover", { who: "alice" })
        assert_empty @told.select { it.first == :invited },
                     "a link for no invitation was handed over"
        assert_equal 0, @store.count(:invites)
    end

    def test_a_rolled_back_ask_is_not_counted_by_name
        @given = { recovery: {}, limits: { recover_by_name: 1 } }
        vetoed = true
        app.define_method(:sesam_recovery_asked) do |_name, store|
            store.rollback! if vetoed
        end
        call(:post, "/session/recover", { who: "alice" })
        vetoed = false
        call(:post, "/session/recover", { who: "alice" })
        assert_equal 1, @told.count { it.first == :invited },
                     "an ask making no link was counted by name"
    end
end
