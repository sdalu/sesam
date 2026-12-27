# frozen_string_literal: true

require "web_support"

# A confirmation's failures are counted per kind of proof: a wrong app
# code and a wrong password fill budgets of their own, and a right
# proof of one kind forgets its own kind's count, never another's.
# Each wrong try comes from an address of its own, so that only the
# credential's count can lock.
class ConfirmKindsCountedTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")
    PEERS = (1..7).map { "203.0.113.#{it}" }.freeze

    # The application asks for the app beside the password.
    def setup
        super
        @given = { proofs: %w[totp], totp: TOTP }
        app.define_method(:sesam_confirm_by) do |_name, usable, _purpose|
            usable - %w[code fresh]
        end
    end

    def test_a_right_password_leaves_the_app_s_count
        secret = enrolled
        PEERS.first(5).each_index { remove_by(:totp, "000000", it) }
        assert_equal 403, last_response.status
        assert_equal 200, confirm(:current, PASSWORD, 5),
                     "the app's failures held up the password"
        assert_equal 429, remove_by(:totp, code(secret, 1), 6),
                     "a right password forgot the app's failures"
    end

    def test_a_right_app_code_leaves_the_password_s_count
        secret = enrolled
        PEERS.first(5).each_index { confirm(:current, "not it", it) }
        assert_equal 403, last_response.status
        assert_equal 200, confirm(:totp, code(secret, 1), 5),
                     "the password's failures held up the app"
        assert_equal 429, confirm(:current, PASSWORD, 6),
                     "a right app code forgot the password's failures"
    end

    private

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
