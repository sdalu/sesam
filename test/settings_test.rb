# frozen_string_literal: true

require "ipaddr"

require "test_helper"
require "sesam/passkey"
require "settings_laid"

# What an application tells sesam, refused when no gate could work
# with it.
class SettingsTest < Minitest::Test
    include SettingsLaid

    # A name that would make no header, realm or env key is refused.
    def test_an_application_name_is_one_header_word
        ["", "my shop", "shop_2", "café", "2shop"].each do |bad|
            assert_raises(Sesam::Settings::Error, bad) { settings(app: bad) }
        end
        assert_equal "X-My-shop-Sign-In",
                     settings(app: "my-shop").sign_in_header
    end

    def test_the_names_follow_the_application
        app = settings(app: "shop")
        assert_equal 'Bearer realm="shop"', app.realm
        assert_equal "X-Shop-Sign-In", app.sign_in_header
        assert_equal "shop.internal", app.internal
    end

    def test_networks_are_read_or_refused
        app = settings(lan: ["192.0.2.0/24"], proxies: ["127.0.0.1"])
        assert app.lan?("192.0.2.9")
        refute app.lan?("198.51.100.9")
        refute app.lan?("nowhere")
        assert app.proxy?("127.0.0.1")
        assert_raises(Sesam::Networks::Error) { settings(lan: ["x"]) }
    end

    # A LAN without its proxies said is refused, [] saying none (so is
    # a session: test/settings_proxies_wanted_test.rb); the proxies
    # need no LAN.
    def test_a_lan_wants_its_proxies_given
        error = assert_raises(Sesam::Settings::Error) do
            settings(lan: ["192.0.2.0/24"])
        end
        assert_match(/\Aproxies: /, error.message)
        refute settings(lan: ["192.0.2.0/24"], proxies: []).proxy?("192.0.2.9")
        assert settings(proxies: ["127.0.0.1"]).proxy?("127.0.0.1")
        refute settings(lan: []).lan?("192.0.2.9")
    end

    # nil is no list: `proxies: nil` would pass for "given" beside a
    # LAN, and `lan: nil` for none.
    NO_LIST = [[{ lan: nil, proxies: [] }, "lan"],
               [{ lan: ["192.0.2.0/24"], proxies: nil }, "proxies"],
               [{ lan: [], proxies: nil }, "proxies"],
               [{ lan: "192.0.2.0/24", proxies: [] }, "lan"],
               [{ lan: [], proxies: "127.0.0.1" }, "proxies"]].freeze

    def test_a_lan_or_proxies_that_is_no_list_is_refused
        NO_LIST.each do |given, key|
            error = assert_raises(Sesam::Settings::Error, given.inspect) do
                settings(**given)
            end
            assert_match(/\A#{key}: /, error.message)
        end
    end

    def test_networks_given_as_a_list_object_are_kept
        lan = Sesam::Networks.new(["192.0.2.0/24"])
        assert settings(lan:, proxies: Sesam::Networks.new([]))
            .lan?("192.0.2.9")
    end

    # An IPAddr given keeps its mask (its to_s would not).
    def test_networks_given_as_addresses_keep_their_mask
        lan = Sesam::Networks.new([IPAddr.new("192.0.2.0/24")])
        assert settings(lan:, proxies: []).lan?("192.0.2.9")
        assert Sesam::Networks.new([IPAddr.new("192.0.2.0/24")])
                              .include?("192.0.2.200")
        refute lan.include?("192.0.3.1")
    end

    def test_an_unknown_setting_is_refused
        error = assert_raises(Sesam::Settings::Error) { settings(lna: []) }
        assert_match(/lna/, error.message)
    end

    # A store, or a callable yielding one; anything else refused.
    def test_a_store_is_a_store_or_a_callable
        store = Sesam::SequelStore.new(Sequel.sqlite)
        Sesam::Settings.new(store:, api_keys: true).store do |held|
            assert_same store, held
        end
        [1, "store", Object.new, Sequel.sqlite].each do |store|
            assert_raises(Sesam::Settings::Error) do
                Sesam::Settings.new(store:, api_keys: true)
            end
        end
    end

    # The role lists as given, in their order: none unless said.
    def test_the_role_lists_are_as_given
        assert_empty settings.sign_in
        session = Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)
        made = settings(session:, fresh_for: 60, sign_in: %w[password],
                        api_keys: false)
        assert_equal %w[password], made.sign_in
        refute made.api_keys?
        assert settings.api_keys?
    end

    # An app named wants a Totp.
    def test_an_app_wants_its_totp
        session = Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)
        totp = Sesam::Totp.new("t" * 32, issuer: "app")
        assert_same totp, settings(session:, fresh_for: 60,
                                   sign_in: %w[password],
                                   second: %w[totp], totp:).totp
        assert_raises(Sesam::Settings::Error) do
            settings(second: %w[totp], sign_in: %w[password], session:,
                     fresh_for: 60)
        end
    end
end
