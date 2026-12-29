# frozen_string_literal: true

require "test_helper"

# A session lasts what the settings say now, not what they said when
# it was issued: a cookie whose expiry lies past its issue moment plus
# the current lifetime (marked_for, for a marked session) is refused,
# so lowering either shortens the sessions already given.
class SessionLifetimeTest < Minitest::Test
    SECRET = "s" * 40
    AT = Time.at(1_800_000_000)

    GENS = Sesam::Users::Gens.new(sessions: "S" * 16, given: "G" * 16,
                                  ways: "W" * 16)

    def session(lifetime, **)
        Sesam::Session.new(SECRET, lifetime:, **)
    end

    def env(cookie)
        { "HTTP_COOKIE" => "__Host-sesam_session=#{cookie[:value]}" }
    end

    def test_a_lifetime_lowered_refuses_a_longer_session
        cookie = session(7200).cookie_for("alice", "/", how: "password",
                                                        gens: GENS, now: AT)
        later = AT + 60
        assert_equal "alice",
                     session(7200).name_from(env(cookie), "/", now: later)
        assert_nil session(600, marked_for: 600).name_from(env(cookie), "/",
                                                           now: later),
                   "a session longer than the lifetime now admitted"
    end

    def test_a_marked_for_lowered_refuses_a_longer_marked_session
        cookie = session(7200).cookie_for("alice", "/", how: "as", by: "x",
                                                        gens: GENS, now: AT)
        later = AT + 60
        assert_equal "alice",
                     session(7200).name_from(env(cookie), "/", now: later)
        shorter = session(7200, marked_for: 600)
        assert_nil shorter.name_from(env(cookie), "/", now: later),
                   "a marked session longer than marked_for now admitted"
    end

    # A lifetime, and a marked_for given, are seconds, a whole number
    # more than 0: none, less, or a fraction would last no session.
    def test_a_duration_is_whole_seconds_more_than_zero
        [0, -5, 1.5, 7200.5, "60"].each do |bad|
            refused(/\Alifetime: seconds, a whole number/, bad) do
                session(bad)
            end
            refused(/\Amarked_for: seconds, a whole number/, bad) do
                session(7200, marked_for: bad)
            end
        end
    end

    # The error is the duration's own: a lifetime too small for the
    # default marked_for, or marked_for above the lifetime, would refuse
    # some of these on another count.
    def refused(said, bad, &)
        failed = assert_raises(ArgumentError, &)
        assert_match said, failed.message, "#{bad.inspect}: another refusal"
    end

    def test_a_duration_of_whole_seconds_is_taken
        assert session(1, marked_for: 1)
        assert session(7200, marked_for: 1)
        assert session(7200, marked_for: 7200)
    end

    # The edge: a session lasting exactly the lifetime is the lifetime's.
    def test_a_session_of_the_lifetime_is_admitted
        short = session(600, marked_for: 600)
        cookie = short.cookie_for("alice", "/", how: "password", gens: GENS,
                                                now: AT)
        assert_equal "alice", short.name_from(env(cookie), "/", now: AT + 599),
                     "a session of exactly the lifetime refused"
    end
end
