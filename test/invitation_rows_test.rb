# frozen_string_literal: true

require "delegate"

require "test_helper"

# An invitation's row is gone once the invitation is: accepted,
# withdrawn by a newer one, or withdrawn by Users#uninvite. Single use
# is the row deleted in the transaction that spends it: of two
# accepting at once, the one that deletes no row spends nothing.
class InvitationRowsTest < Minitest::Test
    NOW = Time.new(2026, 11, 15, 10, 0)

    # A store on which another acceptance deletes an invitation's row just
    # before this one does, as two at once would on a database.
    class Raced < SimpleDelegator
        def delete(table, **equal)
            __getobj__.delete(table, **equal) if table == :invites
            __getobj__.delete(table, **equal)
        end
    end

    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        @users.add("alice", now: NOW)
    end

    def test_accepted_its_row_is_gone
        token = @users.invite("alice", now: NOW)
        assert_equal "alice", @users.accept_invitation(token, now: NOW)
        assert_equal 0, @store.count(:invites), "an accepted row is kept"
    end

    def test_withdrawn_by_a_newer_one_its_row_is_gone
        @users.invite("alice", now: NOW)
        newer = @users.invite("alice", now: NOW + 1)
        assert_equal 1, @store.count(:invites), "a withdrawn row is kept"
        assert_equal "alice", @users.invitation(newer, now: NOW + 2).user
    end

    def test_uninvited_its_row_is_gone
        @users.invite("alice", now: NOW)
        assert_equal 1, @users.uninvite("alice", now: NOW + 1)
        assert_equal 0, @store.count(:invites), "a withdrawn row is kept"
    end

    # The loser of a race spends nothing: no user, its block not run.
    def test_of_two_at_once_one_wins
        token = @users.invite("alice", now: NOW)
        ran = false
        raced = Sesam::Users.new(Raced.new(@store))
        assert_nil raced.accept_invitation(token, now: NOW) { ran = true },
                   "a row another deleted is spent twice"
        refute ran, "the loser's block ran"
    end

    # A row marked used (by a sesam that kept them) stays closed.
    def test_a_row_marked_used_is_closed
        token = @users.invite("alice", now: NOW)
        @store.update(:invites, { used_at: Sesam::Stamp.ms(NOW) },
                      user: "alice")
        assert_nil @users.invitation(token, now: NOW + 1)
        assert_nil @users.accept_invitation(token, now: NOW + 1)
    end
end
