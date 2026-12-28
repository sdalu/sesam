# frozen_string_literal: true

require "ipaddr"

require "test_helper"
require "sesam/passkey"
require "suite_policies"

# What an application tells sesam, refused when no gate could work
# with it.
class SettingsTest < Minitest::Test
    STORE = ->(&block) { block.call(TestStore.fresh) }

    def settings(**)
        given = SuitePolicies.laid({ api_keys: true, ** })
        Sesam::Settings.new(store: STORE, **given)
    end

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

    # A LAN without its proxies said is refused, [] saying none; the
    # proxies need no LAN.
    def test_a_lan_wants_its_proxies_given
        error = assert_raises(Sesam::Settings::Error) do
            settings(lan: ["192.0.2.0/24"])
        end
        assert_match(/\Aproxies: /, error.message)
        refute settings(lan: ["192.0.2.0/24"], proxies: []).proxy?("192.0.2.9")
        assert settings(proxies: ["127.0.0.1"]).proxy?("127.0.0.1")
        refute settings(lan: []).lan?("192.0.2.9")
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

    # A passkey ends in a session: none to give, no passkey; passkeys
    # named in no list, none either, and one given is refused.
    def test_a_passkey_wants_a_session_and_to_be_named
        passkey = Sesam::Passkey.new("https://app.example.org")
        assert_raises(Sesam::Settings::Error) { settings(passkey:) }
        session = Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)
        assert_same passkey,
                    settings(passkey:, session:, fresh_for: 60,
                             sign_in: %w[passkey]).passkey
        assert_raises(Sesam::Settings::Error) do
            settings(passkey:, session:, fresh_for: 60, sign_in: %w[password])
        end
    end

    # Only nil is no passkey: false is not a Passkey, and is refused as
    # a totp: false is.
    def test_a_passkey_false_is_refused
        session = Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)
        error = assert_raises(Sesam::Settings::Error) do
            settings(passkey: false, session:, fresh_for: 60,
                     sign_in: %w[passkey])
        end
        assert_includes error.message, "a Sesam::Passkey, not a FalseClass"
    end

    # A passkey kept as a proof alone is kept, and wants one given; a
    # kind no list may name, or one without a session, is refused.
    def test_second_proofs_are_checked
        passkey = Sesam::Passkey.new("https://app.example.org")
        session = Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)
        kept = settings(passkey:, session:, fresh_for: 60,
                        sign_in: %w[password], second: %w[passkey])
        assert_same passkey, kept.passkey
        [{ second: %w[sms], session: }, { second: %w[passkey], session: },
         { second: %w[passkey], passkey: }].each do |given|
            refused = -> { settings(sign_in: %w[password], **given) }
            assert_raises(Sesam::Settings::Error, &refused)
        end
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
