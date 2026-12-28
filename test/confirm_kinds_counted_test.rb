# frozen_string_literal: true

require "web_support"

# A confirmation's failures are counted per kind of proof: a wrong app
# code and a wrong password fill budgets of their own, and a right
# proof of one kind forgets its own kind's count, never another's.
# Most wrong tries come from an address of their own, so that only the
# credential's count can lock; those from one address show the count
# by name and address is a confirmation's own, per kind too, and never
# the sign-in's second step's.
class ConfirmKindsCountedTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")
    PEERS = (1..7).map { "203.0.113.#{it}" }.freeze

    # The application asks for the app beside the password.
    def setup
        super
        @given = { second: %w[totp code], totp: TOTP }
        hooks.define_method(:confirm_by) do |_ctx, _name, usable, _purpose|
            usable - %w[code fresh]
        end
    end

    def test_a_right_password_leaves_the_app_s_count
        secret = enrolled
        PEERS.first(5).each_index { remove_by(:totp, "000000", it) }
        assert_refusal 403, "second_refused", last_response.status
        assert_equal 200, confirm(:current, PASSWORD, 5),
                     "the app's failures held up the password"
        assert_refusal 429, "too_many_tries",
                       remove_by(:totp, code(secret, 1), 6),
                       "a right password forgot the app's failures"
    end

    def test_a_right_app_code_leaves_the_password_s_count
        secret = enrolled
        PEERS.first(5).each_index { confirm(:current, "not it", it) }
        assert_refusal 403, "current_password_refused", last_response.status
        assert_equal 200, confirm(:totp, code(secret, 1), 5),
                     "the password's failures held up the app"
        assert_refusal 429, "too_many_tries",
                       confirm(:current, PASSWORD, 6),
                       "a right app code forgot the password's failures"
    end

    def test_confirmation_slips_leave_the_sign_in_second_open
        secret = enrolled
        5.times { confirm(:totp, "000000", 0) }
        assert_refusal 403, "second_refused", last_response.status
        pending = signed_in_again
        assert_equal 200, call(:post, "/session/second",
                               { pending:, totp: code(secret, 1) },
                               peer: PEERS.first),
                     "confirmation slips locked the sign-in's second step"
    end

    def test_one_kind_s_slips_from_one_address_leave_another_open
        mailed = codes_confirming
        enrolled
        5.times { confirm(:totp, "000000", 0) }
        assert_refusal 403, "second_refused", last_response.status
        call(:post, "/session/confirm/code", peer: PEERS.first)
        body = { sent: reply.dig("data", "sent"), code: mailed.last }
        assert_equal 200, call(:post, "/confirm", body, peer: PEERS.first),
                     "the app's slips locked a mailed code's confirmation"
    end

    private

    # alice signed in again by password from the first address: her
    # pending token.
    def signed_in_again
        clear_cookies
        call(:post, "/session/password", { name: "alice", password: PASSWORD },
             peer: PEERS.first)
        reply.dig("data", "pending")
    end

    # The application sends codes, and a mailed one confirms too: those
    # sent.
    def codes_confirming
        hooks.remove_method(:confirm_by)
        hooks.define_method(:confirm_by) do |_ctx, _, usable, _|
            usable - %w[fresh]
        end
        mailed = []
        hooks.define_method(:send_code) do |_ctx, _name, code, _why|
            mailed << code
            true
        end
        mailed
    end

    def code(secret, ahead = 0) = TOTP.code(secret, TOTP.step + ahead)

    def confirm(field, value, peer)
        call(:post, "/confirm", { field => value }, peer: PEERS.fetch(peer))
    end

    def remove_by(field, value, peer)
        call(:delete, "/totp", { field => value }, peer: PEERS.fetch(peer))
    end

    # alice signed in and enrolled, this step spent: her secret.
    def enrolled
        signed_in_as_alice
        call(:post, "/totp/secret", { current: PASSWORD })
        secret, pending = reply["data"].values_at("secret", "pending")
        call(:post, "/totp", { pending:, totp: code(secret) })
        secret
    end
end
