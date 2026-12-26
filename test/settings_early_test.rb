# frozen_string_literal: true

require "test_helper"

# Settings no gate could work with are refused when given, not at the
# first request they reach: the reserved names, the mount, and a passkey
# nothing would use.
class SettingsEarlyTest < Minitest::Test
    STORE = ->(&block) { block.call(TestStore.fresh) }

    def settings(**) = Sesam::Settings.new(store: STORE, **)

    def session = Sesam::Session.new("s" * 40, lifetime: 3600)

    def test_reserved_is_a_list_of_names
        ["root", nil, %i[root], ["root", 1], { root: true }].each do |bad|
            assert_raises(Sesam::Settings::Error, "reserved: #{bad.inspect}") do
                settings(reserved: bad)
            end
        end
        assert_equal %w[root], settings(reserved: %w[root]).reserved
    end

    def test_the_mount_is_a_path_or_none
        ["app", "app/", " /app"].each do |bad|
            assert_raises(Sesam::Settings::Error, "mount: #{bad.inspect}") do
                settings(mount: bad)
            end
        end
        assert_equal "/app", settings(mount: "/app").mount
        assert_equal "", settings.mount
    end

    # A passkey neither accepted nor a proof is a setting that does
    # nothing: refused, not dropped.
    def test_a_passkey_nothing_uses_is_refused
        error = assert_raises(Sesam::Settings::Error,
                              "an unused passkey was dropped") do
            settings(passkey: Object.new, session:, accept: %w[key password])
        end
        assert_match(/passkey/, error.message)
    end
end
