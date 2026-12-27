# frozen_string_literal: true

require "web_support"

# What a spent invitation does to its user's password (reset_password):
# "keep", "drop" or "drop_unless_recovery" (the default: dropped by an
# administrator's invitation, with the app it drops, kept by a recovery
# link, which strips nothing). An invitation spent on a password ends
# with that new password whatever the setting: the resets run first.
class ResetPasswordTest < Minitest::Test
    include WebSupport

    # Whether alice still holds her password after an invitation spent
    # on a passkey: [by an administrator's invitation, by a recovery
    # link].
    KEPT = { "keep" => [true, true], "drop" => [false, false],
             "drop_unless_recovery" => [false, true] }.freeze

    def setup
        super
        users.password!("alice", PASSWORD)
    end

    def test_the_default
        assert_equal "drop_unless_recovery", settings.reset_password
    end

    def test_another_value_is_refused
        error = assert_raises(Sesam::Settings::Error) do
            settings(reset_password: "lose")
        end
        assert_match(/\Areset_password: one of /, error.message)
    end

    KEPT.each do |value, expected|
        %w[administrator recovery].zip(expected) do |kind, kept|
            define_method("test_#{value}_by_#{kind}") do
                @given = { reset_password: value }
                passkey_spent(kind == "recovery")
                assert_equal kept, users.password?("alice"),
                             "reset_password: #{value}, kept by #{kind}"
            end
        end
    end

    def test_a_password_spend_sets_the_new_one
        @given = { reset_password: "drop" }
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
