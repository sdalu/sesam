# frozen_string_literal: true

require "web_support"

# A code is sent only where send_code answers true: a String (a
# message id, a status) or any other result is a code not sent, as
# nil is, and gives no `sent` token for a code nobody received. Nor is
# it counted against codes_sent: a sender failing once must not hold
# back the next code for the window.
class CodeSentTrueTest < Minitest::Test
    include WebSupport

    def setup
        super
        coded
        users.password!("alice", PASSWORD)
    end

    def test_a_code_sent_answers_true_alone
        sender { "sent" }
        assert_equal 422, code_asked
        assert_equal "code_not_sent", reply["code"]
        sender { true }
        assert_equal 202, code_asked
    end

    def test_a_code_not_sent_is_not_counted
        coded(codes_sent: 1)
        sender { nil }
        assert_refusal 422, "code_not_sent", code_asked
        sender { true }
        assert_equal 202, code_asked, "a code not sent was counted"
    end

    private

    # The application built again asking a code at a second step,
    # with the limits given.
    def coded(**limits)
        @given = { second: %w[code], limits: }
        @app = nil
        hooks.define_method(:second_by) { |_ctx, _, _, usable| usable }
    end

    # The application's sender answering what the block gives, the
    # earlier one removed first so that a second definition on the same
    # class warns of no redefinition.
    def sender(&answer)
        hooks.send(:remove_method, :send_code) if
            hooks.method_defined?(:send_code, false)
        hooks.define_method(:send_code) { |*| answer.call }
    end

    # A code asked for a pending sign-in by password.
    def code_asked
        assert_equal 202, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
        call(:post, "/session/second/code",
             { pending: reply.dig("data", "pending") })
    end
end
