# frozen_string_literal: true

require "web_support"

# A link whose invitation the application rolled back (store.rollback!
# in sesam_recovery_asked) is handed over to no one: nothing was kept,
# and a token for no invitation would mail a link that opens nothing.
class RecoveryRolledBackTest < Minitest::Test
    include WebSupport

    def test_a_rolled_back_invitation_is_not_handed_over
        @given = { recovery: true }
        @profiles["alice"] = { email: "alice@example.org" }
        app.define_method(:sesam_recovery_asked) do |_name, store|
            store.rollback!
        end
        assert_equal 202, call(:post, "/session/recover", { who: "alice" })
        assert_empty @told.select { it.first == :invited },
                     "a link for no invitation was handed over"
        assert_equal 0, @store.count(:invites)
    end
end
