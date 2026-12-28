# frozen_string_literal: true

require "web_support"

# A code is sent only where sesam_send_code answers true: a String (a
# message id, a status) or any other result is a code not sent, as
# nil is, and gives no `sent` token for a code nobody received.
class CodeSentTrueTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { second: %w[code] }
        app.define_method(:sesam_second_by) { |_, _, usable| usable }
        users.password!("alice", PASSWORD)
    end

    def test_a_code_sent_answers_true_alone
        sender { "sent" }
        assert_equal 422, code_asked
        assert_equal "code_not_sent", reply["code"]
        sender { true }
        assert_equal 202, code_asked
    end

    private

    # The application's sender answering what the block gives, the
    # earlier one removed first so that a second definition on the same
    # class warns of no redefinition.
    def sender(&answer)
        app.send(:remove_method, :sesam_send_code) if
            app.method_defined?(:sesam_send_code, false)
        app.define_method(:sesam_send_code) { |*| answer.call }
    end

    # A code asked for a pending sign-in by password.
    def code_asked
        assert_equal 202, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
        call(:post, "/session/second/code",
             { pending: reply.dig("data", "pending") })
    end
end
