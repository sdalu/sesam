# frozen_string_literal: true

require "mailed_code_support"

# A mailed code confirming a change, where the application names it: a
# code made to confirm signs no one in, and a sign-in's codes spend none
# of a confirmation's.
class MailedCodeConfirmTest < Minitest::Test
    include MailedCodeSupport

    # A code made to confirm is no sign-in's.
    def test_a_confirmation_s_code_signs_no_one_in
        signed_in_without_a_second
        call(:post, "/session/confirm/code")
        sent = reply.dig("data", "sent")
        clear_cookies
        @asks[0] = true
        assert_refusal 403, "second_refused",
                       second(first_proof, sent, @sent.last[1])
    end

    def test_a_mailed_code_confirms_where_named
        hooks.define_method(:confirm_by) { |*| %w[code] }
        signed_in_without_a_second
        assert_equal 202, call(:post, "/session/confirm/code")
        body = { sent: reply.dig("data", "sent"), code: @sent.last[1] }
        assert_equal 200, call(:post, "/confirm", body)
        assert_refusal 403, "second_refused", call(:post, "/confirm", body)
    end

    # A code is its user's: bruno's, however right, confirms nothing of
    # alice's.
    def test_another_user_s_code_confirms_nothing
        hooks.define_method(:confirm_by) { |*| %w[code] }
        call(:post, "/session/confirm/code",
             "HTTP_AUTHORIZATION" => "Bearer #{BRUNO}")
        body = { sent: reply.dig("data", "sent"), code: @sent.last[1] }
        assert_equal ["bruno", :confirm], @sent.last.values_at(0, 2)
        signed_in_without_a_second
        assert_refusal 403, "second_refused", call(:post, "/confirm", body),
                       "bruno's code confirmed alice's change"
    end

    # A sign-in's codes and a confirmation's are counted apart: who
    # holds the password spends none of the owner's confirmations.
    def test_sign_in_codes_spend_no_confirmation_s
        pending = first_proof
        3.times { request_code(pending) }
        signed_in_without_a_second
        assert_equal 202, call(:post, "/session/confirm/code")
    end
end
