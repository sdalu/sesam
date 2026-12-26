# frozen_string_literal: true

require "test_helper"

# A user's generations (Users#gens), random, each renewed to end what
# was given under it.
class UsersGensTest < Minitest::Test
    def setup
        @users = Sesam::Users.new(TestStore.fresh)
        @users.add("alice")
    end

    # A name removed then added again holds none of the old sessions.
    def test_a_user_added_again_keeps_none_of_the_old_sessions
        before = @users.gens("alice")
        @users.remove("alice")
        @users.add("alice")
        after = @users.gens("alice")
        refute_equal before.sessions, after.sessions, "a generation came back"
        refute_equal before.given, after.given, "a generation came back"
        assert_nil @users.gens("carol")
    end

    # Ending the sessions is a new sessions generation, the given one
    # left.
    def test_ending_the_sessions_renews_theirs_alone
        before = @users.gens("alice")
        @users.end_sessions!("alice")
        after = @users.gens("alice")
        refute_equal before.sessions, after.sessions, "sessions left as were"
        assert_equal before.given, after.given, "given renewed with sessions"
    end

    # Ending what was given is a new given generation alone.
    def test_ending_what_was_given_renews_its_alone
        before = @users.gens("alice")
        @users.end_given!("alice")
        after = @users.gens("alice")
        refute_equal before.given, after.given, "given left as it was"
        assert_equal before.sessions, after.sessions, "sessions renewed too"
    end
end
