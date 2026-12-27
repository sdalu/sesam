# frozen_string_literal: true

require "test_helper"

# Users#invite issues again only where its own insert met another
# invitation: a Conflict the block raises (the caller's work in the
# invitation's transaction) is the caller's, raised at once, the block
# run once and nothing kept.
class InviteBlockConflictTest < Minitest::Test
    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        @users.add("alice")
    end

    def test_the_block_s_conflict_is_raised_at_once
        runs = 0
        assert_raises(Sesam::Conflict) do
            @users.invite("alice") do
                runs += 1
                raise Sesam::Conflict, "the caller's"
            end
        end
        assert_equal 1, runs, "the caller's work was run again"
        assert_equal 0, @store.count(:invites)
    end
end
