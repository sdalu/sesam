# frozen_string_literal: true

require "test_helper"

# The bounds sesam reads a password's cost within, a marked session's
# length, and what is accepted where no session is given.
class ReviewDecisionsTest < Minitest::Test
    STORE = Sesam::JsonStore.new(File.join(Dir.mktmpdir, "s.json"))
    SESSION = Sesam::Session.new("s" * 40, lifetime: 60)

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
    # asked for; unless asked, it is the shorter of the two.
    def test_a_marked_session_given_too_long_is_refused
        assert_raises(ArgumentError) do
            Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 120)
        end
        Sesam::Session.new("s" * 40, lifetime: 60)
    end

    # Without a session only keys are accepted unless said; saying a
    # browser's way in without one is refused.
    def test_without_a_session_keys_alone_are_accepted
        assert_equal %w[key], Sesam::Settings.new(store: STORE).accept.to_a
        assert_equal %w[key passkey password],
                     Sesam::Settings.new(store: STORE, session: SESSION)
                                    .accept.to_a
        assert_raises(Sesam::Settings::Error) do
            Sesam::Settings.new(store: STORE, accept: %w[key password])
        end
    end
end
