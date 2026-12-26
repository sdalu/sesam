# frozen_string_literal: true

require "test_helper"

# A session's cookie carries its user's generations (Users#gens), and
# only the format that does is read.
class SessionGensTest < Minitest::Test
    SECRET = "s" * 40
    AT = Time.at(1_800_000_000)
    GENS = Sesam::Users::Gens.new(sessions: "S" * 16, given: "G" * 16,
                                  ways: "W" * 16)

    def session = Sesam::Session.new(SECRET, lifetime: 3600)

    def env(value) = { "HTTP_COOKIE" => "sesam_session=#{value}" }

    # A session reads back whole: whose, when, how, by whom, and the
    # generations of its user's it was given under.
    def test_a_session_reads_back_with_its_generations
        value = session.cookie_for("alice", "/", how: "password", gens: GENS,
                                                 now: AT)[:value]
        held = session.held_from(env(value), now: AT + 60)
        assert_equal ["alice", 1_800_000_000_000, "password", nil,
                      GENS.sessions, GENS.given], held.to_h.values
    end

    # A session is made under its user's generations: none, no cookie.
    def test_a_session_needs_generations
        assert_raises(ArgumentError) do
            session.cookie_for("alice", "/", how: "password")
        end
        assert_raises(ArgumentError) do
            session.cookie_for("alice", "/", how: "password", gens: nil)
        end
    end

    # The format before generations (NAME:ISSUED_MS, under the secret
    # itself) is read no more: every such session signs out once.
    def test_an_old_format_cookie_is_nobody
        old = Sesam::Signed.stamp("alice:1800000000000", Time.now + 60,
                                  SECRET)
        assert_nil session.held_from(env(old)), "an old cookie was read"
        marked = Sesam::Signed.stamp("alice:1800000000000:as:root",
                                     Time.now + 60, SECRET)
        assert_nil session.held_from(env(marked)), "an old cookie was read"
    end
end
