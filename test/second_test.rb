# frozen_string_literal: true

require "web_support"

# A second proof after the password, where the application asks one
# (sesam_second_by): a passkey of the user's own, possession enough. The
# first answers 202 with a pending token and no session; the second
# gives the session, its pair said.
class SecondTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { second: %w[passkey] }
        @client = WebAuthn::FakeClient.new(ORIGIN)
        signed_in_as_alice
        register
        clear_cookies
    end

    def test_a_password_then_a_passkey_signs_in
        pending = first_proof
        assert_equal %w[passkey], reply.dig("data", "second")
        assert_nil last_response.headers["Set-Cookie"]
        assert_refusal 401, "sign_in_required", call(:get, "/secret")
        assert_equal 200, second(pending)
        call(:get, "/session")
        assert_equal "password+passkey", reply.dig("data", "how")
    end

    def test_a_pending_sign_in_is_spent_once
        pending = first_proof
        second(pending)
        assert_equal 404, call(:post, "/session/second", { pending: })
        assert_equal "pending_closed", reply["code"]
    end

    # Ended with the user's sessions; another token is none.
    def test_a_pending_sign_in_ends_with_the_sessions
        pending = first_proof
        users.end_sessions!("alice")
        assert_refusal 404, "pending_closed",
                       call(:post, "/session/second/challenge", { pending: })
        link = session.tokens.issue("link", "alice", data: "root",
                                                     store: @store)
        assert_refusal 404, "pending_closed",
                       call(:post, "/session/second", { pending: link })
    end

    # Nothing given is said, not counted.
    def test_no_second_proof_given_is_asked_for
        pending = first_proof
        6.times { call(:post, "/session/second", { pending: }) }
        assert_equal [403, "confirmation_required", { "by" => "passkey" }],
                     [last_response.status, reply["code"], reply["values"]]
        assert_equal 200, second(pending)
    end

    # A wrong one is counted, and the password does not lift it.
    def test_wrong_second_proofs_are_counted_past_the_password
        stranger = WebAuthn::FakeClient.new(ORIGIN)
        stranger.create(challenge: "eHh4eHh4")
        5.times do
            assert_refusal 403, "second_refused", second(first_proof, stranger)
        end
        assert_equal "second_refused", reply["code"]
        assert_refusal 429, "too_many_tries", second(first_proof)
    end

    # The application decides: asking nothing signs in at once.
    def test_the_application_asks_nothing
        app.define_method(:sesam_second_by) { |*| [] }
        assert_equal 200, sign_in_by_password
    end

    # The hook answers an Array: nil is a programming error, raised
    # (a 500, as any hook raising), never a sign-in with no second
    # step; [] alone skips it.
    def test_the_application_answering_no_array_is_an_error
        app.define_method(:sesam_second_by) { |*| nil }
        error = assert_raises(Sesam::Error) { sign_in_by_password }
        assert_match(/sesam_second_by.*NilClass/, error.message)
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret"),
                       "nil gave a session"
    end

    # Asking what the user cannot give is refused.
    def test_the_application_asks_what_cannot_be_given
        Sesam::Passkeys.new(@store).clear("alice")
        app.define_method(:sesam_second_by) { |*| %w[passkey] }
        assert_equal 403, sign_in_by_password
        assert_equal "second_unavailable", reply["code"]
    end

    private

    def register
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "key" })
    end

    def sign_in_by_password
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
    end

    # The first proof given: its pending token.
    def first_proof
        assert_equal 202, sign_in_by_password
        reply.dig("data", "pending")
    end

    def second(pending, client = @client)
        call(:post, "/session/second/challenge", { pending: })
        got = client.get(challenge: reply.dig("data", "challenge"))
        call(:post, "/session/second", { pending:, credential: got })
    end
end
