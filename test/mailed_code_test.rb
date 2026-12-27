# frozen_string_literal: true

require "web_support"

# A code the application sends (sesam_send_code), where it offers one
# and names it: given back with the token that names it, once, for its
# own purpose, closed past its guesses; its token never carries it.
class MailedCodeTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { proofs: %w[code] }
        hooked
        users.password!("alice", PASSWORD)
    end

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
        assert_equal 403, second(other, sent, code),
                     "a code sent for one pending sign-in completed another"
        assert_equal 200, second(first, sent, code)
    end

    # A code made to confirm is no sign-in's.
    def test_a_confirmation_s_code_signs_no_one_in
        signed_in_without_a_second
        call(:post, "/session/confirm/code")
        sent = reply.dig("data", "sent")
        clear_cookies
        @asks[0] = true
        assert_equal 403, second(first_proof, sent, @sent.last[1])
    end

    def test_a_mailed_code_confirms_where_named
        app.define_method(:sesam_confirm_by) { |*| %w[code] }
        signed_in_without_a_second
        assert_equal 202, call(:post, "/session/confirm/code")
        body = { sent: reply.dig("data", "sent"), code: @sent.last[1] }
        assert_equal 200, call(:post, "/confirm", body)
        assert_equal 403, call(:post, "/confirm", body)
    end

    def test_codes_sent_are_counted
        pending = first_proof
        3.times { assert_equal 202, request_code(pending) }
        assert_equal 429, request_code(pending)
    end

    # A sign-in's codes and a confirmation's are counted apart: who
    # holds the password spends none of the owner's confirmations.
    def test_sign_in_codes_spend_no_confirmation_s
        pending = first_proof
        3.times { request_code(pending) }
        signed_in_without_a_second
        assert_equal 202, call(:post, "/session/confirm/code")
    end

    def test_a_code_not_sent_is_said
        app.remove_method(:sesam_send_code)
        app.define_method(:sesam_send_code) { |*| nil }
        assert_equal 422, request_code(first_proof)
        assert_equal "code_not_sent", reply["code"]
    end

    private

    def throttle = app.settings.sesam.throttle

    # The application sends codes (kept in @sent) and asks a second
    # proof while @asks says so.
    def hooked
        @sent = sent = []
        app.define_method(:sesam_send_code) do |name, code, why|
            sent << [name, code, why]
            true
        end
        @asks = asks = [true]
        app.define_method(:sesam_second_by) do |_name, _first, usable|
            asks.first ? usable : []
        end
    end

    def signed_in_without_a_second
        @asks[0] = false
        signed_in_as_alice
    end

    def first_proof
        assert_equal 202, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
        reply.dig("data", "pending")
    end

    def request_code(pending)
        call(:post, "/session/second/code", { pending: })
    end

    # A code asked for the pending sign-in: its token.
    def code_for(pending)
        assert_equal 202, request_code(pending)
        reply.dig("data", "sent")
    end

    def second(pending, sent, code)
        call(:post, "/session/second", { pending:, sent:, code: })
    end
end
