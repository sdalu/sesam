# frozen_string_literal: true

require "web_support"

# What an invitation spent on a passkey does to its user's password
# (password_on_passkey, :keep or :drop, in the policy of whoever issued
# it, an administrator or a recovery link: each issuer's apart). An
# invitation spent on a password ends with that new password whatever
# the policy: the resets run first.
class ResetPasswordTest < Minitest::Test
    include WebSupport

    def setup
        super
        users.password!("alice", PASSWORD)
    end

    def test_another_value_is_refused
        error = assert_raises(Sesam::Settings::Error) do
            settings(invitation: { password_on_passkey: "lose" })
        end
        assert_match(/\Ainvitation: password_on_passkey: one of /,
                     error.message)
    end

    { "administrator" => :invitation, "recovery" => :recovery }
        .each do |kind, issuer|
            %i[keep drop].each do |value|
                define_method("test_#{value}_by_#{kind}") do
                    @given = { recovery: {},
                               issuer => { password_on_passkey: value } }
                    passkey_spent(kind == "recovery")
                    assert_equal value == :keep, users.password?("alice"),
                                 "password_on_passkey: #{value}, by #{kind}"
                end
            end
        end

    # Each issuer's policy apart: an administrator's dropping, a
    # recovery link's keeping.
    def test_each_issuer_s_own
        @given = { recovery: { password_on_passkey: :keep },
                   invitation: { password_on_passkey: :drop } }
        passkey_spent(true)
        assert users.password?("alice"), "a recovery link dropped it"
        passkey_spent(false)
        refute users.password?("alice"), "an administrator's kept it"
    end

    # A password sign_in does not name is an administrator's to drop: a
    # recovery link, a mailbox alone, leaves it.
    def test_a_recovery_link_keeps_a_password_undeclared
        @given = { sign_in: %w[passkey], recovery: {} }
        passkey_spent(true)
        assert users.password?("alice"), "a recovery link dropped it"
    end

    def test_a_password_spend_sets_the_new_one
        @given = { invitation: { password_on_passkey: :drop } }
        token = users.invite("alice")
        assert_equal 200, call(:post, "/session/invite",
                               { token:, password: "n" * 12 })
        assert users.password_match?("alice", "n" * 12),
               "the new password was dropped"
    end

    private

    def passkey_spent(recovery)
        token = users.invite("alice", recovery:)
        client = WebAuthn::FakeClient.new(ORIGIN)
        call(:post, "/session/invite/challenge", { token: })
        made = client.create(challenge: reply.dig("data", "challenge"),
                             user_verified: true)
        assert_equal 201, call(:post, "/session/invite/passkey",
                               { token:, credential: made })
    end
end
