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

    def env(value) = { "HTTP_COOKIE" => "__Host-sesam_session=#{value}" }

    # A session reads back whole: whose, when, how, by whom, and the
    # generations of its user's it was given under.
    def test_a_session_reads_back_with_its_generations
        value = session.cookie_for("alice", "/", how: "password", gens: GENS,
                                                 now: AT)[:value]
        held = session.held_from(env(value), "/", now: AT + 60)
        assert_equal ["alice", 1_800_000_000_000, "password", nil,
                      GENS.sessions, GENS.given, nil, nil], held.to_h.values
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

    # A value of a format carrying no generations (NAME:ISSUED_MS, a
    # marked one's how and by after it) is nobody's, signed under the
    # key a session's cookie is read under.
    def test_a_cookie_with_no_generations_is_nobody
        now = Sesam::Stamp.ms(AT)
        ["alice:#{now}", "alice:#{now}:as:root"].each do |value|
            stamped = session.send(:stamp, value, AT + 60, "/")
            assert_nil session.held_from(env(stamped), "/", now: AT), value
        end
    end

    # Nor is a whole one signed under the secret itself, or under the
    # key derived from it for no path.
    def test_a_cookie_under_no_path_s_key_is_nobody
        value = "alice:#{Sesam::Stamp.ms(AT)}:#{GENS.sessions}:" \
                "#{GENS.given}:password:"
        key = OpenSSL::HMAC.digest("SHA256", SECRET,
                                   Sesam::Session::COOKIE_KEY)
        [SECRET, key].each do |under|
            stamped = Sesam::Signed.stamp(value, AT + 60, under)
            assert_nil session.held_from(env(stamped), "/", now: AT)
        end
    end
end
