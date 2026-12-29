# frozen_string_literal: true

require "minitest/mock"

require "web_support"

# A name is mailed a link ten times a day at most for one address
# asking (Settings::LIMITS recover_by_try_day), besides three times a
# throttle's window, and thirty for all of them (recover_by_name_day):
# past that, the same answer, no more mail, so that nobody is mailed
# without end, and one stranger's asks leave the owner theirs. Time
# passes on the throttles' clock (Throttle.now); each link is spent
# before the next ask, since none is made over one still open.
class RecoveryDailyTest < Minitest::Test
    include WebSupport

    STRANGER = "198.51.100.66"
    OWNER = "203.0.113.9"
    WINDOW = 901

    def setup
        super
        @given = { recovery: {} }
        @profiles["alice"] = { email: "alice@example.org" }
        @start = Sesam::Throttle.now
    end

    def test_an_address_has_a_name_mailed_ten_times_a_day
        12.times { ask(STRANGER, it * WINDOW) }
        assert_equal 10, mailed, "mailed more than ten times a day"
        ask(STRANGER, 86_401 + (12 * WINDOW))
        assert_equal 11, mailed, "not mailed the next day"
    end

    # A stranger asking each time the last link lapsed spends no ask of
    # the owner's.
    def test_a_stranger_s_ten_leave_the_owner_s
        12.times { ask(STRANGER, it * WINDOW) }
        ask(OWNER, 12 * WINDOW)
        assert_equal 11, mailed, "a stranger's asks held the owner's back"
    end

    # An IPv6 subscriber is counted by the /64 they hold whole.
    def test_an_ipv6_address_is_counted_by_its_network
        5.times { ask("2001:db8:0:1::#{it + 1}", 0) }
        assert_equal 3, mailed, "a new address in one /64 was a new count"
    end

    # From however many addresses, thirty a day, the last bound.
    def test_a_name_is_mailed_thirty_times_a_day_in_all
        31.times { ask("198.51.100.#{it}", 0) }
        assert_equal 30, mailed, "a name mailed more than thirty times"
    end

    # An ask whose link is not handed over gives back each of the three
    # counts.
    %i[recover_by_try recover_by_try_day recover_by_name_day].each do |one|
        define_method(:"test_a_link_not_handed_over_spends_no_#{one}") do
            @given = { recovery: {}, limits: { one => 1 } }
            failing_once
            capture_io { 2.times { ask(OWNER, 0) } }
            assert_equal 1, mailed, "a link not handed over was counted"
            ask(OWNER, 0)
            assert_equal 1, mailed, "one handed over was not"
        end
    end

    # The day's count is sesam's own: the application's settings hold
    # none of it.
    def test_the_day_s_count_is_not_the_application_s
        refute_respond_to app, :sesam_recovery_daily,
                          "the day's count is kept in the application"
    end

    private

    # The first hand-over failing, each after it told.
    def failing_once
        told = @told
        failing = [true]
        hooks.define_method(:send_invitation) do |_ctx, name, token|
            next false if failing.pop
            told << [:invited, name, token]
            true
        end
    end

    # alice asked for by `peer`, `ahead` seconds on, the hand-over
    # waited for (WebSupport#call), and the link spent.
    def ask(peer, ahead)
        Sesam::Throttle.stub(:now, @start + ahead) do
            assert_equal 202, call(:post, "/session/recover",
                                   { who: "alice" }, peer:)
        end
        @told.each { users.accept_invitation(it.last) if it.first == :invited }
    end

    def mailed = @told.count { it.first == :invited }
end
