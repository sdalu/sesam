# frozen_string_literal: true

require "test_helper"

# Settings no gate could work with are refused when given, not at the
# first request they reach: the reserved names, the cookie path, and a
# passkey nothing would use.
class SettingsEarlyTest < Minitest::Test
    STORE = ->(&block) { block.call(TestStore.fresh) }

    def settings(**)
        Sesam::Settings.new(store: STORE, api_keys: true, proxies: [], **)
    end

    def session = Sesam::Session.new("s" * 40, lifetime: 3600)

    def test_reserved_is_a_list_of_names
        ["root", nil, %i[root], ["root", 1], { root: true }].each do |bad|
            assert_raises(Sesam::Settings::Error, "reserved: #{bad.inspect}") do
                settings(reserved: bad)
            end
        end
        assert_equal %w[root], settings(reserved: %w[root]).reserved
    end

    # The cookies' path is a path from "/", the whole site unless
    # given: "" is refused, "/" saying the whole site.
    def test_the_cookie_path_is_a_path_from_the_root
        ["", "app", "app/", " /app"].each do |bad|
            assert_raises(Sesam::Settings::Error,
                          "cookie_path: #{bad.inspect}") do
                settings(cookie_path: bad)
            end
        end
        assert_equal "/app", settings(cookie_path: "/app").cookie_path
        assert_equal "/", settings.cookie_path
    end

    # `mount` is no setting: the cookies' path is `cookie_path`.
    def test_mount_is_not_a_setting
        error = assert_raises(Sesam::Settings::Error) do
            settings(mount: "/app")
        end
        assert_equal "not a setting: mount", error.message
    end

    # A passkey no list names is a setting that does nothing: refused,
    # not dropped.
    def test_a_passkey_nothing_uses_is_refused
        error = assert_raises(Sesam::Settings::Error,
                              "an unused passkey was dropped") do
            settings(passkey: Object.new, session:, sign_in: %w[password])
        end
        assert_match(/passkey/, error.message)
    end
end
