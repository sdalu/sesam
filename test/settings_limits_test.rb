# frozen_string_literal: true

require "web_support"

# Every limit a route counts against is a setting (`limits:`, a Hash
# over Settings::LIMITS' keys), each today's value unless given: a
# given one is the one counted, and an unknown key or a count that is
# no whole number more than 0 is refused when the Settings is made.
# The running services (the counters, the outbox) are held apart from
# the frozen configuration (Sesam::Services), which they do not freeze.
class SettingsLimitsTest < Minitest::Test
    include WebSupport

    TODAY = { sign_in_by_try: 5, sign_in_by_peer: 20, passkey_by_peer: 20,
              challenges_by_peer: 60, second_by_try: 5, second_by_name: 5,
              confirm_by_credential: 5, lookups_by_peer: 20,
              code_guesses: 5, codes_sent: 3, recover_by_peer: 20,
              recover_by_try: 3, recover_by_try_day: 10,
              recover_by_name_day: 30 }.freeze

    def test_each_limit_is_today_s_value_unless_given
        assert_equal TODAY, Sesam::Settings::LIMITS
        assert_equal TODAY, settings.limits.to_h
    end

    def test_a_limit_given_is_the_one_counted
        @given = { limits: { sign_in_by_try: 2 } }
        users.password!("alice", PASSWORD)
        2.times { sign_in("wrong password!") }
        assert_refusal 429, "too_many_tries",
                       sign_in(PASSWORD),
                       "the limit given was not counted"
        assert_equal 5, app.test_settings.limits.second_by_name
    end

    def test_a_limit_no_gate_could_count_is_refused
        [{ sign_in_by_try: 0 }, { codes_sent: 2.5 }, { codes_sent: "3" },
         { by_whim: 3 }, { recover_by_name: 3 }, { recover_by_day: 10 },
         [3]].each do |given|
            error = assert_raises(Sesam::Settings::Error,
                                  "limits: #{given.inspect} taken") do
                settings(limits: given)
            end
            assert_match(/\Alimits: /, error.message)
        end
    end

    # The configuration frozen, what counts and delivers not.
    def test_the_services_run_apart_from_the_frozen_configuration
        made = settings
        assert_predicate made, :frozen?
        assert_predicate made.limits, :frozen?
        %i[throttle recovery_daily outbox].each do |service|
            refute_predicate made.public_send(service), :frozen?,
                             "#{service} frozen with the configuration"
        end
    end

    private

    def sign_in(password)
        call(:post, "/session/password", { name: "alice", password: })
    end
end
