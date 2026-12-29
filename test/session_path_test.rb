# frozen_string_literal: true

require "test_helper"

# A session's cookies are scoped to a path the application gave, and a
# session is read under that path alone.
class SessionPathTest < Minitest::Test
    GENS = Sesam::Users::Gens.new(sessions: "S" * 16, given: "G" * 16,
                                  ways: "W" * 16)

    # Names of the application's own, which go under any path.
    def session
        Sesam::Session.new("s" * 40, lifetime: 3600, cookie: "app_session",
                                     ceremony: "app_ceremony")
    end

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

    # A session is one under the path it was given for alone, whatever
    # it was given by: another path, another spelling of it, is none.
    def test_a_session_of_another_path_is_nobody
        [{ how: "password" }, { how: "as", by: "x" }].each do |mark|
            held = sent(given("alice", "/app", **mark))
            assert_equal "alice", session.name_from(held, "/app")
            ["/", "/ap", "/app/", "/app/x"].each do |path|
                assert_nil session.name_from(held, path), "read under #{path}"
            end
        end
    end

    # Each cookie of the name is read, in order: the first that opens is
    # the session, sixteen of them at most.
    def test_the_first_cookie_that_opens_is_the_session
        held = sent("no", "%FF", "%", given("bo", "/a"), given("alice", "/"),
                    given("bruno", "/"))
        assert_equal "alice", session.name_from(held, "/")
    end

    def test_a_flood_of_cookies_is_not_read
        { 15 => "alice", 16 => nil }.each do |dead, name|
            held = sent(*["no"] * dead, given("alice", "/"))
            assert_equal [name], [session.name_from(held, "/")],
                         "past #{dead} dead cookies"
        end
    end

    def test_a_path_that_is_no_path_reads_nothing
        assert_raises(ArgumentError) { session.name_from({}, "") }
    end

    private

    # `name`'s session's cookie given under `path`, by password unless
    # said.
    def given(name, path, how: "password", **)
        session.cookie_for(name, path, how:, gens: GENS, **)[:value]
    end

    # A request holding a session cookie of each of `values`, in order,
    # after another cookie.
    def sent(*values)
        held = values.map { "app_session=#{it}" }
        { "HTTP_COOKIE" => ["a=1", *held].join("; ") }
    end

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
