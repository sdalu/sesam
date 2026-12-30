# frozen_string_literal: true

require "totp_held"

# A user locked between their two proofs: the sign-in pending goes with
# all that was given out, and unlocking does not bring it back.
class LockingSecondTest < Minitest::Test
    include TotpHeld

    def test_a_second_proof_completes_nothing
        pending = started
        users.lock!("alice")
        assert_closed pending
        users.unlock!("alice")
        assert_closed pending
        assert_equal 200, completed(started)
    end

    private

    # The first proof given: the token of what is pending.
    def started
        users.password!("alice", PASSWORD) unless users.password?("alice")
        assert_equal 202, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
        reply.dig("data", "pending")
    end

    def completed(pending)
        call(:post, "/session/second", { pending:, totp: code })
    end

    def assert_closed(pending)
        assert_equal [404, "pending_closed"], [completed(pending),
                                               reply["code"]]
    end
end
