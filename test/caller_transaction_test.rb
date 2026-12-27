# frozen_string_literal: true

require "web_support"

# No change of sesam's runs inside a transaction the caller opened:
# its effects (a cookie, a notice) would escape that transaction's
# rollback. A confirmation, a change and a token's spend each raise
# Sesam::Error there, and keep nothing; outside one they run.
class CallerTransactionTest < Minitest::Test
    include WebSupport

    # Routes doing sesam's work inside a transaction of their own.
    WRAPPED = {
        "/wrapped/confirm" => -> { sesam_confirm!(sesam_body) },
        "/wrapped/change" => -> { sesam_confirm!(sesam_body) { nil } },
        "/wrapped/spend" => -> { sesam_spend!("email", "x") }
    }.freeze

    def app
        @app ||= super.tap do |built|
            WRAPPED.each do |path, work|
                built.post(path) do
                    settings.sesam.store do |store|
                        store.transaction { instance_exec(&work) }
                    end
                end
            end
        end
    end

    def test_a_confirmation_in_a_caller_s_transaction_raises
        assert_inside("/wrapped/confirm")
    end

    def test_a_change_in_a_caller_s_transaction_raises
        assert_inside("/wrapped/change")
    end

    def test_a_spend_in_a_caller_s_transaction_raises
        assert_inside("/wrapped/spend")
    end

    def test_outside_one_a_change_runs
        signed_in_as_alice
        assert_equal 200, call(:post, "/confirm", { current: PASSWORD })
    end

    private

    def assert_inside(path)
        signed_in_as_alice
        failed = assert_raises(Sesam::Error, "#{path} ran in it") do
            call(:post, path, { current: PASSWORD })
        end
        assert_match(/inside a caller's transaction/, failed.message)
    end
end
