# frozen_string_literal: true

require "web_support"

# What an administrator's invitation does to the API keys a user had
# (its policy's keys): :drop, a key that leaked stops working with the
# account recovered, or :keep (a recovery link's:
# test/reset_kinds_test.rb).
class ResetKeysTest < Minitest::Test
    include WebSupport

    def test_keep_keeps_them
        @given = { invitation: { keys: :keep } }
        assert_equal 1, keys_after_reset
    end

    def test_drop_said
        @given = { invitation: { keys: :drop } }
        assert_equal 0, keys_after_reset
    end

    def test_another_value_is_refused
        error = assert_raises(Sesam::Settings::Error) do
            settings(invitation: { keys: "drop" })
        end
        assert_match(/\Ainvitation: keys: one of keep, drop/, error.message)
    end

    # A reset refused (a password too short) leaves the keys.
    def test_a_refused_reset_leaves_the_keys
        token = users.invite("alice")
        assert_refusal 422, "password_too_short",
                       call(:post, "/session/invite",
                            { token:, password: "short" })
        assert_equal 1, @store.count(:user_keys, user: "alice")
    end

    private

    # alice's keys left once an invitation of hers is spent on a
    # password.
    def keys_after_reset
        token = users.invite("alice")
        assert_equal 200, call(:post, "/session/invite",
                               { token:, password: "z" * 12 })
        @store.count(:user_keys, user: "alice")
    end
end
