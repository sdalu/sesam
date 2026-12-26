# frozen_string_literal: true

require "test_helper"

# One token service (Tokens), each token for one purpose of
# Tokens::PURPOSES: bound to its user's generations as the purpose
# says, read without being spent, spent once in the store.
class TokensTest < Minitest::Test
    NOW = Time.utc(2026, 11, 15, 12)

    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        @users.add("alice")
        @tokens = Sesam::Tokens.new("s" * 40)
    end

    def issue(purpose, user = "alice", **)
        @tokens.issue(purpose, user, store: @store, now: NOW, **)
    end

    def read(purpose, token)
        @tokens.read(purpose, token, store: @store, now: NOW)
    end

    def spend!(purpose, token)
        @tokens.spend!(purpose, token, store: @store, now: NOW)
    end

    def test_a_token_reads_back_its_user_data_and_expiry
        found = read("link", issue("link", data: "root"))
        assert_equal ["alice", "root", NOW + 900], found.to_h.values
    end

    def test_reading_spends_nothing_and_a_spend_is_once
        token = issue("second", data: "password:totp")
        refute_nil read("second", token)
        refute_nil spend!("second", token), "an open token did not spend"
        assert_nil spend!("second", token), "a token spent twice"
        assert_nil read("second", token), "a spent token reads"
    end

    def test_a_spend_rolled_back_is_none
        token = issue("totp")
        @store.transaction do
            spend!("totp", token)
            @store.rollback!
        end
        refute_nil read("totp", token), "a spend outlived its rollback"
    end

    def test_a_token_is_its_purpose_s_alone
        token = issue("code.sign_in")
        assert_nil read("code.confirm", token)
        assert_nil read("app.email", issue("app.phone"))
    end

    # Bound to sessions: ended with the user's sessions, not with what
    # was given on their behalf. Bound to given: ended with either.
    def test_each_purpose_ends_with_its_generations
        second = issue("second")
        link = issue("link")
        @users.end_given!("alice")
        refute_nil read("second", second), "end_given! ended a second"
        assert_nil read("link", link), "end_given! left a link open"
        link = issue("link")
        @users.end_sessions!("alice")
        assert_nil read("second", second), "end_sessions! left a second"
        assert_nil read("link", link), "end_sessions! left a link open"
    end

    # A name removed and added again holds none of the old tokens.
    def test_a_name_added_again_holds_no_old_token
        token = issue("app.email")
        @users.remove("alice")
        @users.add("alice")
        assert_nil read("app.email", token), "an old token came back"
    end

    # A sign-in's ceremony is bound to nobody: no user to name.
    def test_a_purpose_bound_to_none_needs_no_user
        token = issue("ceremony.sign_in", "", data: "challenge")
        assert_equal "challenge", read("ceremony.sign_in", token).data
    end

    def test_a_token_is_made_within_its_purpose_s_bounds
        assert_equal NOW + 600, read("totp", issue("totp")).expires
        assert_equal NOW + 60, read("totp", issue("totp", seconds: 60)).expires
        assert_raises(ArgumentError) { issue("totp", seconds: 601) }
        assert_raises(ArgumentError) { issue("totp", seconds: 0) }
        assert_raises(ArgumentError) { issue("app.email", seconds: 86_401) }
    end

    def test_a_token_is_made_for_a_purpose_a_user_and_text
        assert_raises(ArgumentError) { issue("nothing") }
        assert_raises(ArgumentError) { issue("app.Bad") }
        assert_raises(ArgumentError) { issue("link", data: "\xFF".b) }
        assert_raises(ArgumentError) { issue("link", "nobody") }
    end

    def test_each_purpose_is_one_frozen_row
        purposes = Sesam::Tokens::PURPOSES
        assert purposes.frozen? && purposes.values.all?(&:frozen?)
        assert_equal [900, :given], purposes.fetch("link").to_h.values.drop(1)
        assert_equal [300, :none],
                     purposes.fetch("ceremony.sign_in").to_h.values.drop(1)
    end
end
