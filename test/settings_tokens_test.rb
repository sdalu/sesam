# frozen_string_literal: true

require "test_helper"

# The token service is the Settings': the one the Session signs with,
# made from its secret, and none where there is no session.
class SettingsTokensTest < Minitest::Test
    STORE = Sesam::JsonStore.new(File.join(Dir.mktmpdir, "s.json"))

    def test_the_tokens_are_the_session_s
        session = Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)
        settings = Sesam::Settings.new(store: STORE, api_keys: true, session:,
                                       proxies: [], fresh_for: 60)
        assert_same session.tokens, settings.tokens
        assert_nil Sesam::Settings.new(store: STORE, api_keys: true).tokens
    end
end
