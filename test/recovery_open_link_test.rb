# frozen_string_literal: true

require "minitest/mock"

require "web_support"

# Recovery is no lever to lock a user out of it: while they hold an
# open recovery link, an ask mails nothing and counts nothing, since
# their mailbox holds a link that works; asks are counted only when a
# link is made. However many ask in a day, from however many
# addresses, a link still comes once the one mailed has lapsed. Time
# passes on the throttles' clock (Throttle.now) and on the
# invitations' (Time.now) apart.
class RecoveryOpenLinkTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { recovery: true }
        @profiles["alice"] = { email: "alice@example.org" }
    end

    def test_an_open_link_is_not_mailed_again
        start = Sesam::Throttle.now
        11.times { |round| asked_at(start + (round * 901), round) }
        assert_equal 1, mailed, "a link was mailed over an open one"
    end

    def test_once_the_link_lapsed_a_new_one_is_mailed
        start = Sesam::Throttle.now
        11.times { |round| asked_at(start + (round * 901), round) }
        later = Time.now + 3601
        Time.stub(:now, later) { asked_at(start + (11 * 901), 11) }
        assert_equal 2, mailed, "the asks over an open link were counted"
    end

    private

    # Asked at `at` on the throttles' clock, from an address of its own
    # each time, so that the count by address plays no part.
    def asked_at(at, round)
        Sesam::Throttle.stub(:now, at) do
            call(:post, "/session/recover", { who: "alice" },
                 peer: "198.51.100.#{round}")
        end
    end

    def mailed = @told.count { it.first == :invited }
end
