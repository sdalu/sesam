# frozen_string_literal: true

require "minitest/mock"

require "web_support"

# A name is mailed a link ten times a day at most
# (Settings::LIMITS recover_by_day), besides three times a throttle's window:
# past that, the same answer, no more mail, so that nobody is mailed
# without end by someone waiting out each window. Time passes on the
# throttles' clock (Throttle.now); each link is spent before the next
# ask, since none is made over one still open.
class RecoveryDailyTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { recovery: true }
        @profiles["alice"] = { email: "alice@example.org" }
    end

    def test_a_name_is_mailed_ten_times_a_day
        start = Sesam::Throttle.now
        12.times do |round|
            # Three each window, a window and a second apart.
            at = start + ((round / 3) * 901)
            Sesam::Throttle.stub(:now, at) { assert_equal 202, ask("alice", round) }
        end
        assert_equal 10, mailed, "a name is mailed more than ten times a day"
    end

    def test_a_day_later_it_is_mailed_again
        start = Sesam::Throttle.now
        12.times do |round|
            at = start + ((round / 3) * 901)
            Sesam::Throttle.stub(:now, at) { ask("alice", round) }
        end
        Sesam::Throttle.stub(:now, start + 86_401) { ask("alice", 13) }
        assert_equal 11, mailed, "a name is not mailed the next day"
    end

    # The day's count is sesam's own: the application's settings hold
    # none of it.
    def test_the_day_s_count_is_not_the_application_s
        refute_respond_to app, :sesam_recovery_daily,
                          "the day's count is kept in the application"
    end

    private

    # Asked from an address of its own each time, so that the count by
    # address plays no part; the hand-over waited for (WebSupport#call),
    # and the link spent.
    def ask(who, round)
        status = call(:post, "/session/recover", { who: },
                      peer: "198.51.100.#{round}")
        @told.each { users.accept_invitation(it.last) if it.first == :invited }
        status
    end

    def mailed = @told.count { it.first == :invited }
end
