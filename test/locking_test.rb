# frozen_string_literal: true

require "test_helper"

# A user locked (Users#lock!): nothing of theirs opens anything, and
# what they hold is kept, for #unlock! to give back; what was given out
# (sessions, links, tokens) is not.
class LockingTest < Minitest::Test
    PASSWORD = "a long enough password"

    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        @users.add("alice")
        @users.password!("alice", PASSWORD)
        @key = @users.key("alice")
    end

    def test_a_user_locked_is_no_one_s_identity
        assert_equal [true, true], opened
        @users.lock!("ALICE")
        assert @users.locked?("Alice")
        assert_equal [false, false], opened
        assert_nil @users.identity("alice", how: "password")
        assert_equal "alice", @users.key_owner(@key), "the key is still theirs"
    end

    def test_unlocked_all_that_is_theirs_opens_again
        @users.lock!("alice")
        assert @users.unlock!("alice")
        refute @users.locked?("alice")
        assert_equal [true, true], opened
        refute @users.unlock!("alice"), "unlocked twice"
    end

    # Whatever was given out ends, and does not come back.
    def test_the_generations_change_once_for_all
        before = @users.gens("alice")
        @users.lock!("alice")
        @users.unlock!("alice")
        after = @users.gens("alice")
        %i[sessions given ways].each do |gen|
            refute_equal before.public_send(gen), after.public_send(gen), gen
        end
    end

    def test_a_link_out_is_withdrawn_for_good_and_none_is_made
        token = @users.invite("alice")
        @users.lock!("alice")
        assert_nil @users.accept_invitation(token)
        error = assert_raises(Sesam::Users::Error) { @users.invite("alice") }
        assert_equal :user_locked, error.said.code
        assert_nil @users.invite("alice", recovery: true)
        @users.unlock!("alice")
        assert_nil @users.invitation(token), "the link came back"
        refute_nil @users.invite("alice")
    end

    # Since when: the first lock's moment, listed.
    def test_locked_twice_is_locked_since_the_first
        since = Time.at(1_800_000_000)
        assert @users.lock!("alice", now: since)
        refute @users.lock!("alice", now: since + 60)
        assert_equal since, @users.list.first.locked
        @users.unlock!("alice")
        assert_nil @users.list.first.locked
    end

    # Not by the generations alone: a cookie given under those of now.
    def test_a_session_of_a_locked_user_admits_no_one
        session = Sesam::Session.new("s" * 40, lifetime: 3600)
        @users.lock!("alice")
        value = session.cookie_for("alice", "/", how: "password",
                                                 gens: @users.gens("alice"))
        env = { "HTTP_COOKIE" => "#{session.cookie}=#{value[:value]}" }
        refute access(session).allow?(env)
        @store.update(:users, { locked_at: nil }, name: "alice")
        assert access(session).allow?(env)
    end

    def test_an_administrator_may_change_what_a_locked_user_holds
        @users.lock!("alice")
        @users.password!("alice", "another long password")
        id = @users.keys_of("alice").first.id
        @users.unkey("alice", id)
        @users.unlock!("alice")
        assert @users.password_match?("alice", "another long password")
    end

    def test_no_user_is_locked_that_is_not_there
        %i[lock! unlock! locked?].each do |call|
            error = assert_raises(Sesam::Users::Error) do
                @users.public_send(call, "zed")
            end
            assert_equal :user_unknown, error.said.code
        end
    end

    private

    def access(session)
        Sesam::Settings.new(store: @store, session:, sign_in: %w[password],
                            fresh_for: 600, proxies: [],
                            invitation: { sessions: :end }).access
    end

    # Whether the password, then the key, say who she is.
    def opened
        [@users.password_match?("alice", PASSWORD),
         !@users.key_identity(@key).nil?]
    end
end
