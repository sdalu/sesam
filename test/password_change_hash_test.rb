# frozen_string_literal: true

require "minitest/mock"

require "web_support"

# A password change hashes the new password (scrypt) only once the
# current one has been checked (Confirm#changed!'s prepare:): a wrong
# current costs the scrypt of its own check alone, and a caller the
# throttle refuses costs none.
class PasswordChangeHashTest < Minitest::Test
    include WebSupport

    NEW = "another long enough password"

    def setup
        super
        @scrypts = 0
        @given = { limits: { sign_in_by_try: 1 } }
        signed_in_as_alice
    end

    def test_a_wrong_current_costs_one_scrypt
        assert_refusal 403, "current_password_refused",
                       change("not the password")
        assert_equal 1, @scrypts, "the new password hashed for a wrong current"
    end

    def test_a_throttled_caller_costs_none
        change("not the password")
        @scrypts = 0
        assert_refusal 429, "too_many_tries", change(PASSWORD)
        assert_equal 0, @scrypts, "scrypt run for a caller refused"
    end

    def test_a_right_current_hashes_the_new_password
        assert_equal 200, change(PASSWORD)
        assert_equal 2, @scrypts, "not the current's check and the new hash"
        assert users.password_match?("alice", NEW)
    end

    private

    # PUT /session/password to NEW, `current` given, scrypt counted.
    def change(current)
        scrypt = OpenSSL::KDF.method(:scrypt)
        counting = lambda do |*args, **opts|
            @scrypts += 1
            scrypt.call(*args, **opts)
        end
        OpenSSL::KDF.stub(:scrypt, counting) do
            call(:put, "/session/password", { current:, password: NEW })
        end
    end
end
