# frozen_string_literal: true

require "web_support"

# A reset by invitation the application refuses, its sesam_changed
# rolling the transaction back (store.rollback!): 409
# change_refused, the invitation still open, the application not told
# of a change (no sesam_notify), and the failed sign-ins still counted.
class InvitationRefusedChangeTest < Minitest::Test
    include WebSupport

    def setup
        super
        @token = users.invite("alice")
        app.define_method(:sesam_changed) { |_, store| store.rollback! }
    end

    def test_on_a_password
        assert_equal 409, call(:post, "/session/invite",
                               { token: @token, password: "z" * 12 })
        assert_refused
        refute users.password?("alice"), "the password is kept"
    end

    def test_on_a_passkey
        client = WebAuthn::FakeClient.new(ORIGIN)
        call(:post, "/session/invite/challenge", { token: @token })
        made = client.create(challenge: reply.dig("data", "challenge"),
                             user_verified: true)
        assert_equal 409, call(:post, "/session/invite/passkey",
                               { token: @token, credential: made })
        assert_refused
        assert_equal 0, @store.count(:passkeys), "the passkey is kept"
    end

    # The failed sign-ins of alice's, five from here, still count: the
    # sixth is refused before it is tried.
    def test_the_tries_are_not_forgotten
        users.password!("alice", PASSWORD)
        5.times do
            call(:post, "/session/password",
                 { name: "alice", password: "wrong" })
        end
        call(:post, "/session/invite", { token: @token, password: "z" * 12 })
        assert_refusal 429, "too_many_tries",
                       call(:post, "/session/password",
                            { name: "alice", password: PASSWORD }),
                       "the tries were forgotten"
    end

    private

    def assert_refused
        assert_equal "change_refused", reply["code"]
        refute_nil users.invitation(@token), "the invitation is spent"
        assert_empty @told.select { it.first == :notify },
                     "the application is told of a change"
    end
end
