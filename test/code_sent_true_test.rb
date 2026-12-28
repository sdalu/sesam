# frozen_string_literal: true

require "web_support"

# A code is sent only where sesam_send_code answers true: a String (a
# message id, a status) or any other result is a code not sent, as
# nil is, and gives no `sent` token for a code nobody received.
class CodeSentTrueTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { proofs: %w[code] }
        app.define_method(:sesam_second_by) { |_, _, usable| usable }
        users.password!("alice", PASSWORD)
    end

    def test_a_code_sent_answers_true_alone
        app.define_method(:sesam_send_code) { |*| "sent" }
        assert_equal 422, code_asked
        assert_equal "code_not_sent", reply["code"]
        app.define_method(:sesam_send_code) { |*| true }
        assert_equal 202, code_asked
    end

    private

    # A code asked for a pending sign-in by password.
    def code_asked
        assert_equal 202, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
        call(:post, "/session/second/code",
             { pending: reply.dig("data", "pending") })
    end
end
