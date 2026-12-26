# frozen_string_literal: true

require "web_support"

# A name is mailed a link ten times a day at most
# (RecoveryRoutes::BY_DAY), besides three times a throttle's window:
# past that, the same answer, no more mail, so that nobody is mailed
# without end by someone waiting out each window.
class RecoveryDailyTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { recovery: true }
        @profiles["alice"] = { email: "alice@example.org" }
    end

    def test_a_name_is_mailed_ten_times_a_day
        start = Time.now
        12.times do |round|
            # Three each window, a window and a second apart.
            at = start + ((round / 3) * 901)
            Time.stub(:now, at) { assert_equal 202, ask("alice", round) }
        end
        assert_equal 10, mailed, "a name is mailed more than ten times a day"
    end

    def test_a_day_later_it_is_mailed_again
        start = Time.now
        12.times do |round|
            at = start + ((round / 3) * 901)
            Time.stub(:now, at) { ask("alice", round) }
        end
        Time.stub(:now, start + 86_401) { ask("alice", 13) }
        assert_equal 11, mailed, "a name is not mailed the next day"
    end

    private

    # Asked from an address of its own each time, so that the count by
    # address plays no part; the hand-over waited for.
    def ask(who, round)
        status = call(:post, "/session/recover", { who: },
                      peer: "198.51.100.#{round}")
        last_request.env[Sesam::Web::RecoveryRoutes::HANDOVER]&.join
        status
    end

    def mailed = @told.count { it.first == :invited }
end
