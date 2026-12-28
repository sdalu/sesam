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
        ["", nil, "a", :"/a", 7].each { refused_everywhere(it) }
    end

    # Nor is one Settings refuses (Settings::Checks): a "." or ".."
    # segment, which no browser asks for, or a character that would end
    # the Path or the cookie in Set-Cookie.
    def test_a_cookie_path_no_browser_asks_for_is_refused
        %w[/app/.. /app/./x /app/%2e /a;Domain=evil /a,b].each do |path|
            refused_everywhere(path)
        end
        assert_equal "/app/.well", session.forget("/app/.well")[:path]
    end

    private

    # `path` refused by every method that makes a cookie.
    def refused_everywhere(path)
        assert_raises(ArgumentError, path.inspect) do
            session.cookie_for("alice", path, how: "password", gens: GENS)
        end
        assert_raises(ArgumentError, path.inspect) do
            session.ceremony_for("abc", path, 300)
        end
        assert_raises(ArgumentError, path.inspect) { session.forget(path) }
    end
end
