# frozen_string_literal: true

require "web_support"

# Keys and sessions, and the users they answer with: asserted on the
# name, since a key admitting the right person under the wrong name is
# worse than a refusal.
class CredentialTest < Minitest::Test
    include WebSupport

    def named(env) = Sesam::Credential.new(settings).name_for(env)

    def bearer(text) = { "HTTP_AUTHORIZATION" => text }

    def test_a_key_answers_with_its_user
        assert_equal "alice", named(bearer("Bearer #{ALICE}"))
        assert_equal "bruno", named(bearer("Bearer #{BRUNO}"))
    end

    def test_an_unknown_key_or_a_prefix_is_nobody
        assert_nil named(bearer("Bearer #{ALICE.succ}"))
        assert_nil named(bearer("Bearer #{ALICE[0, 20]}"))
        assert_nil named(bearer("Bearer "))
        assert_nil named({})
    end

    def test_the_bearer_scheme_is_required
        assert_nil named(bearer(ALICE))
        assert_nil named(bearer("Basic #{ALICE}"))
    end

    # A link must not act.
    def test_a_query_string_key_does_not_admit
        assert_nil named("QUERY_STRING" => "key=#{ALICE}")
    end

    def test_a_session_counts_while_its_user_has_not_ended_it
        held = cookie_env("bruno")
        assert_equal "bruno", named(held)
        users.end_sessions!("bruno", now: Time.now + 1)
        assert_nil named(held)
        assert_nil named(cookie_env("carol"))
    end

    # A session counts while its user's generation is the one it was
    # given under: ended in the very millisecond it was given, it ends.
    def test_ending_sessions_ends_one_given_that_millisecond
        now = Time.now
        held = cookie_env("bruno", now:)
        users.end_sessions!("bruno", now:)
        assert_nil named(held), "a session given as they were ended counts"
    end

    # A name removed and added again holds none of the old sessions.
    def test_a_name_added_again_holds_no_old_session
        held = cookie_env("bruno", now: Time.now + 1)
        users.remove("bruno")
        users.add("bruno")
        assert_nil named(held), "an old session came back with the name"
    end

    # An auth scheme's name is case-insensitive (RFC 7235).
    def test_the_scheme_is_read_whatever_its_case
        assert_equal "alice", named(bearer("bearer #{ALICE}"))
        assert_equal "alice", named(bearer("BEARER #{ALICE}"))
    end
end
