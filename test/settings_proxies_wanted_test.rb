# frozen_string_literal: true

require "test_helper"

# Every failure sesam counts by address, and every LAN caller it
# admits, is read off the request's address: a proxy the Settings were
# not told of is then every client behind it, one stranger's wrong
# passwords refusing them all. So proxies: is said wherever there is a
# session or a LAN, [] for none; a key-only application, which counts
# nothing by address, says nothing.
class SettingsProxiesWantedTest < Minitest::Test
    LAN = { lan: ["192.0.2.0/24"] }.freeze

    def settings(**)
        Sesam::Settings.new(store: ->(&block) { block.call(TestStore.fresh) },
                            api_keys: true, **)
    end

    def session
        { session: Sesam::Session.new("s" * 40, lifetime: 3600), fresh_for: 60 }
    end

    # The message says what [] means and what a proxy left out does.
    def test_a_session_or_a_lan_wants_its_proxies_said
        [session, LAN, { **session, **LAN }].each do |given|
            error = assert_raises(Sesam::Settings::Error) { settings(**given) }
            assert_match(/\Aproxies: .*\[\].*directly.*left out/,
                         error.message)
            assert settings(proxies: [], **given)
            assert settings(proxies: ["127.0.0.1"], **given)
        end
    end

    def test_keys_alone_say_no_proxies
        refute settings.proxy?("127.0.0.1")
        refute settings(lan: []).proxy?("127.0.0.1")
    end
end
