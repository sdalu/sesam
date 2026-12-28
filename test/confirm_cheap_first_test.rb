# frozen_string_literal: true

require "minitest/mock"

require "totp_held"

# A cheap proof confirming a change (an app's code, a mailed one) is
# checked before the change's costly making (Confirm#changed!'s
# prepare:), its spend alone left to the change's transaction: a wrong
# code at a password change runs no scrypt for the new password, and
# a right one is spent once, with the change.
class ConfirmCheapFirstTest < Minitest::Test
    include TotpHeld

    NEW = "another long enough password"

    def setup
        super
        users.password!("alice", PASSWORD)
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        pending = reply.dig("data", "pending")
        call(:post, "/session/second", { pending:, totp: code })
        app.define_method(:sesam_confirm_by) { |*| %w[totp] }
        @scrypts = 0
    end

    def test_a_wrong_code_runs_no_scrypt
        assert_equal 403, change(totp: wrong)
        assert_equal "second_refused", reply["code"]
        assert_equal 0, @scrypts, "the new password hashed for a wrong code"
    end

    def test_a_right_code_changes_the_password_and_is_spent
        assert_equal 200, change(totp: code(1))
        assert_equal 1, @scrypts, "the new password not hashed once"
        assert users.password_match?("alice", NEW), "the change was lost"
        assert_refusal 403, "second_refused",
                       change(totp: code(1)),
                       "the code served twice"
    end

    private

    # PUT /session/password to NEW, confirmed by `given`, scrypt
    # counted.
    def change(**given)
        scrypt = OpenSSL::KDF.method(:scrypt)
        counting = lambda do |*args, **opts|
            @scrypts += 1
            scrypt.call(*args, **opts)
        end
        OpenSSL::KDF.stub(:scrypt, counting) do
            call(:put, "/session/password", { password: NEW, **given })
        end
    end
end
