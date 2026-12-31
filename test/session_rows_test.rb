# frozen_string_literal: true

require "time"

require "sessions_kept"

# Where sessions are kept in the store (own_sessions), a cookie counts
# while its row is there: what ends a session takes the row, a sign-in
# makes one, and none is left behind.
class SessionRowsTest < Minitest::Test
    include SessionsKept

    # A copy of a cookie its browser signed out with opens nothing.
    def test_a_sign_out_ends_the_copies_of_its_cookie
        assert_equal 200, call(:delete, "/session", {}, **@phone)
        assert_equal([401, 200], [@phone, @here].map { secret(it) })
    end

    def test_a_browser_signing_in_again_leaves_no_session_behind
        call(:post, "/session/password",
             { name: "alice", password: PASSWORD }, **@phone)
        assert_equal 401, secret(@phone)
        assert_equal 2, list(@here).size
    end

    # What ends every session leaves no row of them.
    def test_what_ends_them_all_leaves_none
        users.end_sessions!("alice")
        assert_equal 0, @store.count(:user_sessions)
        signed("x")
        users.lock!("alice")
        assert_equal 0, @store.count(:user_sessions)
        assert_equal 401, secret(@here)
    end

    def test_a_password_changed_leaves_the_one_that_changed_it
        assert_equal 200, call(:put, "/session/password",
                               { **CURRENT, password: PASSWORD }, **@here)
        assert_equal 1, list(held).size
        assert_equal 401, secret(@phone)
    end

    def test_last_seen_is_said_once_a_while
        seen = -> { @store.first(:user_sessions, agent: PHONE)[:seen_at] }
        first = seen.call
        travel(600) { secret(@phone) }
        assert_equal first, seen.call
        travel(1000) { secret(@phone) }
        assert_operator seen.call, :>, first
    end

    # The one asking is seen as it asks, days after it last was.
    def test_the_one_asking_is_seen_now
        @store.update(:user_sessions, { seen_at: 0 }, agent: PHONE)
        said = list(@phone).to_h { [it["agent"], it["seen_at"]] }
        assert_operator Time.parse(said[PHONE]), :>, Time.now - 60
    end

    # One acting as alice ends with its giver's sessions: gone from her
    # list too.
    def test_a_session_acting_as_her_leaves_with_its_giver
        users.password!("bruno", PASSWORD)
        call(:post, "/as/alice", {}, **signed("Desk", "bruno"))
        assert_equal %w[password password as], hows
        users.end_sessions!("bruno")
        assert_equal %w[password password], hows
    end

    # Two given in one request: the browser keeps the last.
    def test_the_first_of_two_given_in_a_request_ends
        app.post("/two") do
            %w[one two].each { sesam.sign_in("alice", how: "as", by: it) }
            "done"
        end
        call(:post, "/two", {}, **@here)
        assert_equal [nil, "two"], users.sessions_of("alice").map(&:by)
    end

    def test_those_lapsed_are_not_listed_and_go_at_a_sign_in
        @store.update(:user_sessions, { expires_at: 1 }, agent: PHONE)
        assert_equal 1, list(@here).size
        signed("New")
        assert_equal 0, @store.count(:user_sessions, agent: PHONE)
    end

    # Another's stay until the application sweeps them, one at a time:
    # a sign-in deleting them would hold rows of users it did not lock.
    def test_those_lapsed_of_another_go_by_the_sweep
        users.password!("bruno", PASSWORD)
        @store.update(:user_sessions, { expires_at: 1 }, agent: PHONE)
        signed("Desk", "bruno")
        assert_equal 1, @store.count(:user_sessions, agent: PHONE)
        assert_equal 1, users.sessions_lapsed!
        assert_equal 2, @store.count(:user_sessions)
        assert_raises(Sesam::Error) do
            @store.transaction { users.sessions_lapsed! }
        end
    end

    # A session given in a transaction that keeps nothing leaves none.
    def test_a_sign_in_rolled_back_leaves_no_row
        store = @store
        app.post("/rolled") do
            store.transaction do
                sesam.sign_in("alice", how: "as", by: "x")
                store.rollback!
            end
            "done"
        end
        call(:post, "/rolled", {}, **@here)
        assert_equal 2, @store.count(:user_sessions)
    end

    # A row given under generations no longer theirs (a sign-in in
    # flight as they ended) is no session, listed or not.
    def test_a_row_of_generations_ended_is_not_listed
        gone = { sessions_gen: "x" * 16 }
        @store.update(:user_sessions, gone, agent: PHONE)
        assert_equal ["Desk/2.0"], users.sessions_of("alice").map(&:agent)
        users.end_given!("alice")
        @store.update(:user_sessions, { how: "link" }, agent: "Desk/2.0")
        assert_empty users.sessions_of("alice")
    end

    # The caller's own session ended by a change of the application's:
    # no caller for its next one, in the same request.
    def test_one_ended_by_a_change_makes_no_second
        ended_twice(done = [])
        assert_equal 401, call(:post, "/ended-twice", CURRENT, **@here)
        assert_empty done
    end

    private

    def hows = users.sessions_of("alice").map(&:how)

    # POST /ended-twice: the caller's session ended, then a change.
    def ended_twice(done)
        app.post("/ended-twice") do
            sesam.confirm!(sesam.body) do |_name, store|
                Sesam::Users.new(store).session_ended!(sesam.caller.session)
            end
            sesam.confirm!(sesam.body) { done << true }
        end
    end
end
