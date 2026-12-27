# frozen_string_literal: true

require "web_support"

# What a reset by invitation does to the API keys a user had
# (reset_keys): drop (the default: a key that leaked stops working with
# the account recovered), keep, or drop_unless_recovery
# (test/reset_kinds_test.rb). And recovery_for, the seconds a
# link lasts: a whole number more than 0.
class ResetKeysTest < Minitest::Test
    include WebSupport

    def test_drop_by_default
        assert_equal 0, keys_after_reset
    end

    def test_keep_keeps_them
        @given = { reset_keys: "keep" }
        assert_equal 1, keys_after_reset
    end

    def test_drop_said
        @given = { reset_keys: "drop" }
        assert_equal 0, keys_after_reset
    end

    def test_another_value_is_refused
        error = assert_raises(Sesam::Settings::Error) do
            settings(reset_keys: "lose")
        end
        assert_match(/reset_keys: one of keep, drop, drop_unless_recovery/,
                     error.message)
    end

    # A reset refused (a password too short) leaves the keys.
    def test_a_refused_reset_leaves_the_keys
        token = users.invite("alice")
        assert_equal 422, call(:post, "/session/invite",
                               { token:, password: "short" })
        assert_equal 1, @store.count(:user_keys, user: "alice")
    end

    def test_recovery_for_is_seconds_more_than_zero
        [0, -1, 1.5, "3600", nil].each do |given|
            assert_raises(Sesam::Settings::Error, given.inspect) do
                settings(recovery_for: given)
            end
        end
        assert_equal 60, settings(recovery_for: 60).recovery_for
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
