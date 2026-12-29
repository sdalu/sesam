# frozen_string_literal: true

require "test_helper"

# The bounds sesam reads a password's cost within, a marked session's
# length, and that the ways in are what is said.
class ReviewDecisionsTest < Minitest::Test
    STORE = Sesam::JsonStore.new(File.join(Dir.mktmpdir, "s.json"))
    SESSION = Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)

    # A cost outside the bounds is neither written nor read: N a power
    # of two from 2^10 to 2^22, r and p from 1 to 16.
    def test_a_cost_out_of_bounds_is_neither_written_nor_read
        [{ N: 2**9, r: 8, p: 1 }, { N: 3000, r: 8, p: 1 },
         { N: 2**10, r: 17, p: 1 }, { N: 2**10, r: 8, p: 0 }].each do |cost|
            assert_raises(ArgumentError) { Sesam::Password.digest("x", cost:) }
            kept = "scrypt$#{cost[:N]}$#{cost[:r]}$#{cost[:p]}$c2FsdA$aGFzaA"
            refute Sesam::Password.match?("x", kept)
        end
    end

    # A marked session lasting longer than any session is refused when
    # asked for; unless asked, it is an hour, and a lifetime shorter
    # than that is refused too: nothing is derived from the lifetime.
    def test_a_marked_session_given_too_long_is_refused
        assert_raises(ArgumentError) do
            Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 120)
        end
        assert_raises(ArgumentError) do
            Sesam::Session.new("s" * 40, lifetime: 60)
        end
        Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)
    end

    # Nothing is derived: keys and browsers' ways in are what is
    # said, a session given naming none; saying a browser's way in
    # without one is refused.
    def test_the_ways_in_are_what_is_said
        assert Sesam::Settings.new(store: STORE, api_keys: true).api_keys?
        assert_empty Sesam::Settings.new(store: STORE, api_keys: true,
                                         session: SESSION, proxies: [],
                                         fresh_for: 60).sign_in
        assert_raises(Sesam::Settings::Error) do
            Sesam::Settings.new(store: STORE, sign_in: %w[password])
        end
    end
end
