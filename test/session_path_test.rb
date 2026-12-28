# frozen_string_literal: true

require "test_helper"

# A session's cookies are scoped to a path the application gave.
class SessionPathTest < Minitest::Test
    GENS = Sesam::Users::Gens.new(sessions: "S" * 16, given: "G" * 16,
                                  ways: "W" * 16)

    def session = Sesam::Session.new("s" * 40, lifetime: 3600)

    # A path that is not a String from "/" is refused by every method that
    # makes a cookie, not turned into the root.
    def test_a_cookie_path_that_is_not_a_path_is_refused
        ["", nil, "a", :"/a", 7].each do |path|
            assert_raises(ArgumentError, path.inspect) do
                session.cookie_for("alice", path, how: "password", gens: GENS)
            end
            assert_raises(ArgumentError, path.inspect) do
                session.ceremony_for("abc", path, 300)
            end
            assert_raises(ArgumentError, path.inspect) { session.forget(path) }
        end
    end
end
