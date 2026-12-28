# frozen_string_literal: true

require "totp_held"

# What waits between two calls (a pending second step, a ceremony, a
# TOTP enrolment, a mailed code) is bound to the user's ways generation
# as well as their sessions: a change of a way in kept meanwhile closes
# it. A token spent inside its own change is checked against the
# generations that change holds, so the change's own renewal of them
# closes nothing it spends.
class WaysBoundTest < Minitest::Test
    include TotpHeld

    def setup
        super
        users.password!("alice", PASSWORD)
    end

    def test_a_pending_step_outlived_by_a_change_of_a_way_in_is_refused
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        pending = reply.dig("data", "pending")
        way_in_changed("alice")
        assert_refusal 404, "pending_closed",
                       call(:post, "/session/second", { pending:, totp: code }),
                       "a pending step outlived a change of a way in"
    end

    def test_a_ceremony_spent_inside_its_own_change_is_kept
        @client = WebAuthn::FakeClient.new(ORIGIN)
        value = cookie_env("alice")["HTTP_COOKIE"]
        set_cookie("#{value}; path=/; secure", URI("https://#{HOST}/"))
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        assert_equal 201, call(:post, "/passkeys", { credential: made }),
                     "a ceremony closed by the change that spends it"
    end

    private

    # A change of `name`'s way in kept elsewhere: their ways generation
    # renewed.
    def way_in_changed(name)
        @store.update(:users, { ways_gen: Sesam::Store.random_id }, name:)
    end
end
