# frozen_string_literal: true

require "test_helper"

# A session's cookie names are refused at Session.new
# (ArgumentError) unless apart and each a cookie-name token (RFC
# 6265): one name for both would have every ceremony overwrite the
# session, and one Rack refuses would raise at the first sign-in.
class SessionCookieNamesTest < Minitest::Test
    NOT_TOKENS = ["app session", "", "a;b", "a=b", "a,b", "\"a\"", "a\tb",
                  "aé", "a/b", "(a)", "a@b", "a:b", "a\x7f", "a\nb",
                  "[a]", "{a}", "a?b", "a\\b", "<a>"].freeze

    def session(**) = Sesam::Session.new("s" * 40, lifetime: 3600, **)

    def test_one_name_for_both_cookies_is_refused
        error = assert_raises(ArgumentError) do
            session(cookie: "app", ceremony: "app")
        end
        assert_match(/cookie and ceremony: two names/, error.message)
        assert_raises(ArgumentError) { session(ceremony: session.cookie) }
    end

    # A ceremony's cookie is its kind's: the name given, then the kind.
    def test_a_session_named_as_a_ceremony_s_kind_is_refused
        Sesam::Tokens::CEREMONIES.each do |kind|
            error = assert_raises(ArgumentError, kind) do
                session(cookie: "app_#{kind}", ceremony: "app")
            end
            assert_match(/cookie and ceremony: two names/, error.message)
        end
        assert_equal "app_other", session(cookie: "app_other",
                                          ceremony: "app").cookie
    end

    def test_a_ceremony_of_no_kind_has_no_cookie
        assert_equal "__Host-sesam_ceremony_sign_in",
                     session.ceremony_name("sign_in")
        assert_raises(ArgumentError) { session.ceremony_name("other") }
    end

    def test_a_name_that_is_no_token_is_refused
        NOT_TOKENS.each do |name|
            assert_raises(ArgumentError, name.inspect) { session(cookie: name) }
            assert_raises(ArgumentError, name.inspect) do
                session(ceremony: name)
            end
        end
    end

    def test_the_defaults_and_tokens_pass
        assert_equal %w[__Host-sesam_session __Host-sesam_ceremony],
                     [session.cookie, session.ceremony]
        named = session(cookie: "app_session.v1", ceremony: "app-ceremony~!")
        assert_equal "app-ceremony~!", named.ceremony
    end
end
