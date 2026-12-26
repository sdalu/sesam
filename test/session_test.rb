# frozen_string_literal: true

require "base64"

require "test_helper"

# A browser's session: a name signed with an expiry and its user's
# generations, no secret in it, scoped to the application's mount,
# under the cookie names the application gives.
class SessionTest < Minitest::Test
    Session = Sesam::Session
    SECRET = "s" * 40
    AT = Time.at(1_800_000_000)

    # The generations a session is given under (Users#gens).
    GENS = Sesam::Users::Gens.new(sessions: "S" * 16, given: "G" * 16,
                                  ways: "W" * 16)

    def session(lifetime = 3600, **)
        Session.new(SECRET, lifetime:, **)
    end

    def env(value, name = "sesam_session")
        { "HTTP_COOKIE" => "#{name}=#{value}" }
    end

    # How a session was given rides after its generations: read back,
    # a marked one lasting marked_for, a how unknown refused when made
    # and when read.
    def test_a_session_says_how_it_was_given
        assert_equal [["passkey", nil], ["as", "lan:::1"]],
                     [given(how: "passkey"), given(how: "as", by: "lan:::1")]
    end

    # A marked session lasts marked_for: an hour unless told, never more
    # than a session.
    def test_a_marked_session_is_short
        marked = session(7200).cookie_for("alice", "/", how: "as", by: "x",
                                                        gens: GENS)
        assert_equal 3600, marked[:max_age]
        short = session(7200, marked_for: 600)
        linked = short.cookie_for("bo", "/", how: "link", by: "x", gens: GENS)
        assert_equal 600, linked[:max_age]
        brief = session(60).cookie_for("bo", "/", how: "link", by: "x",
                                                  gens: GENS)
        assert_equal 60, brief[:max_age]
    end

    def test_a_session_given_some_other_way_is_refused
        assert_raises(ArgumentError) { cookie("a", how: "x") }
        assert_raises(ArgumentError) do
            session.cookie_for("a", "/", by: "b", gens: GENS)
        end
        assert_raises(ArgumentError) { cookie("a", how: "as", by: "a b") }
    end

    # A session given on a user's behalf says by whom.
    def test_a_marked_session_names_who_gave_it
        assert_raises(ArgumentError) { cookie("a", how: "as") }
    end

    def test_a_cookie_saying_some_other_way_is_nobody
        value = "alice:1:#{GENS.sessions}:#{GENS.given}:x:"
        stamped = session.send(:stamp, value, Time.now + 60)
        assert_nil session.held_from(env(stamped))
    end

    def test_a_session_says_its_name
        assert_equal "alice", session.name_from(env(cookie("alice")))
    end

    def test_the_cookie_names_are_the_application_s
        named = session(cookie: "app_session", ceremony: "app_ceremony")
        value = named.cookie_for("alice", "/", how: "password",
                                               gens: GENS)[:value]
        assert_equal "alice", named.name_from(env(value, "app_session"))
        assert_nil named.name_from(env(value))
        challenge = named.challenge_cookie("abc", "/")[:value]
        assert_equal "abc",
                     named.challenge_from(env(challenge, "app_ceremony"))
    end

    def test_a_tampered_session_is_nobody
        mac = cookie("alice").split(".").last
        assert_nil named("#{forged("bruno")}.#{mac}")
        assert_nil named(forged("alice"))
        assert_nil named("")
        assert_nil named("#{forged("alice")}.")
    end

    def test_another_secret_s_session_is_nobody
        other = Session.new("t" * 40, lifetime: 3600)
        assert_nil other.name_from(env(cookie("alice")))
    end

    def test_an_expired_session_is_nobody
        value = session(60).cookie_for("alice", "/", how: "password",
                                                     gens: GENS)[:value]
        assert_nil session.name_from(env(value), now: Time.now + 61)
    end

    def test_the_cookie_is_confined_to_the_mount
        cookie = session.cookie_for("alice", "/a", how: "password", gens: GENS)
        assert_equal "/a", cookie[:path]
        assert cookie[:secure]
        assert cookie[:httponly]
        assert_equal :lax, cookie[:same_site]
        root = session.cookie_for("alice", "", how: "password", gens: GENS)
        assert_equal "/", root[:path]
    end

    # A ceremony's challenge, signed for minutes, and only as signed.
    def test_a_challenge_comes_back_for_minutes
        value = session.challenge_cookie("abc", "/")[:value]
        ceremony = env(value, "sesam_ceremony")
        assert_equal "abc", session.challenge_from(ceremony)
        assert_nil session.challenge_from(ceremony, now: Time.now + 301)
        assert_nil session.challenge_from(env("abc", "sesam_ceremony"))
    end

    def test_forgetting_keeps_the_path
        gone = session.forget("/a")
        assert_equal ["", 0, "/a"], gone.values_at(:value, :max_age, :path)
    end

    private

    def named(value) = session.name_from(env(value))

    # A session's cookie value, given by password unless said.
    def cookie(name, how: "password", **)
        session.cookie_for(name, "/", how:, gens: GENS, **)[:value]
    end

    # How and by whom a session made so reads back.
    def given(**mark)
        session.held_from(env(cookie("alice", **mark))).to_h.values_at(:how,
                                                                       :by)
    end

    def forged(name)
        Base64.urlsafe_encode64("#{name} #{Time.now.to_i + 99}",
                                padding: false)
    end
end
