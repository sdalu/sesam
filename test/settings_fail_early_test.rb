# frozen_string_literal: true

require "test_helper"

# Settings refused when given, as Settings::Checks says, rather than
# at the request they would first reach: a throttle that does not
# count, a session or a passkey of another kind, an app's Totp no list
# names, a freshness that is not whole seconds or outlasts the
# session, and a cookie path that would end the cookie's Path or
# that no browser asks for (a recovery link's:
# test/settings_policies_test.rb).
class SettingsFailEarlyTest < Minitest::Test
    STORE = ->(&block) { block.call(TestStore.fresh) }

    # Paths holding a dot segment, as written or encoded.
    DOT_PATHS = %w[/app/.. /app/./x /. /.. /app/. /a/../b /app/%2e
                   /app/%2E%2e/x /app/.%2e].freeze

    # What sesam asks of a throttle.
    class Counting
        def attempt!(*, **) = nil
        def release!(*) = nil
        def retry_in(*, **) = nil
        def clear!(*) = nil
        def clear_prefix!(*) = nil
    end

    def settings(**)
        Sesam::Settings.new(store: STORE, api_keys: true, proxies: [], **)
    end

    def session = Sesam::Session.new("s" * 40, lifetime: 3600)

    def refused(key, value, **)
        error = assert_raises(Sesam::Settings::Error,
                              "#{key}: #{said(value)} was taken") do
            settings(key => value, **)
        end
        assert_match(/\A#{key}: /, error.message)
        error
    end

    # A value as a failure says it: an object by its class alone, its
    # state (a secret) unsaid.
    def said(value)
        plain = [String, Numeric, NilClass, TrueClass, FalseClass]
        plain.any? { value.is_a?(it) } ? value.inspect : value.class.name
    end

    def test_a_throttle_answers_what_sesam_asks_of_it
        [5, false, Object.new].each { refused(:throttle, it) }
        counting = Counting.new
        assert_same counting, settings(throttle: counting).throttle
    end

    def test_a_session_is_a_session
        ["x", Object.new].each { refused(:session, it) }
    end

    def test_a_passkey_kept_is_a_passkey
        refused(:passkey, "x", session:, sign_in: %w[password],
                               second: %w[passkey])
    end

    def test_an_app_s_totp_nothing_offers_is_refused
        totp = Sesam::Totp.new("t" * 32, issuer: "app")
        refused(:totp, totp, session:)
    end

    def test_fresh_for_is_whole_seconds_more_than_zero
        [1.9, nil, "abc", "600", 0, -1].each do |value|
            refused(:fresh_for, value, session:)
        end
        assert_equal 60, settings(fresh_for: 60, session:).fresh_for
    end

    # How recent a proof must be is the application's to say: no
    # default stands in for it where there is a session, and with none
    # there is no moment for it to bound.
    def test_fresh_for_goes_with_a_session_alone
        error = assert_raises(Sesam::Settings::Error) { settings(session:) }
        assert_match(/\Afresh_for: /, error.message)
        refused(:fresh_for, 600)
        assert_nil settings.fresh_for
    end

    # A proof is never older than the session holding it: a fresh_for
    # past the session's lifetime would do nothing; one equal to it
    # counts every live session as fresh.
    def test_fresh_for_is_at_most_the_session_s_lifetime
        error = refused(:fresh_for, 3601, session:)
        assert_match(/lifetime \(3600\)/, error.message)
        assert_equal 3600, settings(fresh_for: 3600, session:).fresh_for
    end

    def test_a_cookie_path_holds_a_path_s_characters_alone
        ["/a;Domain=evil", "/a,b", "/a b", "/a\tb", "/a\nb", "/é"].each do |bad|
            refused(:cookie_path, bad)
        end
        assert_equal "/app-1/x_y.z~",
                     settings(cookie_path: "/app-1/x_y.z~").cookie_path
    end

    # A browser removes "." and ".." segments from every path it asks
    # for (written %2e too), so that a cookie scoped under one is never
    # sent back; a dot within a segment is a name.
    def test_a_cookie_path_holds_no_dot_segment
        DOT_PATHS.each { refused(:cookie_path, it) }
        %w[/app/.well /app/..x /a.b/c /...].each do |path|
            assert_equal path, settings(cookie_path: path).cookie_path
        end
    end
end
