# frozen_string_literal: true

require "mailed_code_support"

# A code the application sends (sesam_send_code), where it offers one
# and names it: given back with the token that names it, once, for its
# own purpose, closed past its guesses; its token never carries it.
class MailedCodeTest < Minitest::Test
    include MailedCodeSupport

    def test_a_password_then_a_mailed_code_signs_in
        pending = first_proof
        assert_equal %w[code], reply.dig("data", "second")
        sent = code_for(pending)
        assert_equal ["alice", :second], @sent.last.values_at(0, 2)
        assert_equal 200, call(:post, "/session/second",
                               { pending:, sent:, code: @sent.last[1] })
        call(:get, "/session")
        assert_equal "password+code", reply.dig("data", "how")
    end

    # The token carries a digest, never the code, and the digest of
    # the pending token it was sent for.
    def test_the_token_does_not_carry_the_code
        sent = code_for(first_proof)
        stamped = Base64.urlsafe_decode64(sent.split(".").first)
        carried = stamped.split.first.split(":", 5)[4]
        data = Base64.urlsafe_decode64(carried)
        assert_match(/\A[\w-]+:\h{64}:\h{64}\z/, data,
                     "not a nonce, a digest and the pending's")
        refute_includes data, @sent.last[1]
    end

    # Past its guesses, a code is closed, even the right one.
    def test_a_code_closes_past_its_guesses
        pending = first_proof
        sent = code_for(pending)
        5.times do
            second(pending, sent, "000000")
            throttle.clear_prefix!("second:")
        end
        assert_equal 403, second(pending, sent, @sent.last[1])
        assert_equal "second_refused", reply["code"]
    end

    # A code sent for one pending sign-in completes no other, even of
    # the same user: whoever holds another's pending token gains
    # nothing from the code mailed for it.
    def test_a_code_completes_its_own_pending_sign_in_alone
        first = first_proof
        sent = code_for(first)
        code = @sent.last[1]
        other = first_proof
        assert_refusal 403, "second_refused",
                       second(other, sent, code),
                       "a code sent for one pending sign-in completed another"
        assert_equal 200, second(first, sent, code)
    end

    def test_codes_sent_are_counted
        pending = first_proof
        3.times { assert_equal 202, request_code(pending) }
        assert_refusal 429, "too_many_tries", request_code(pending)
    end

    def test_a_code_not_sent_is_said
        app.remove_method(:sesam_send_code)
        app.define_method(:sesam_send_code) { |*| nil }
        assert_equal 422, request_code(first_proof)
        assert_equal "code_not_sent", reply["code"]
    end

    private

    def throttle = app.settings.sesam.throttle

    # A code asked for the pending sign-in: its token.
    def code_for(pending)
        assert_equal 202, request_code(pending)
        reply.dig("data", "sent")
    end
end
