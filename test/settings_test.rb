# frozen_string_literal: true

require "ipaddr"

require "test_helper"
require "sesam/passkey"

# What an application tells sesam, refused when no gate could work
# with it.
class SettingsTest < Minitest::Test
    STORE = ->(&block) { block.call(TestStore.fresh) }

    def settings(**) = Sesam::Settings.new(store: STORE, **)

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

    # An IPAddr given keeps its mask (its to_s would not).
    def test_networks_given_as_addresses_keep_their_mask
        lan = Sesam::Networks.new([IPAddr.new("192.0.2.0/24")])
        assert settings(lan:).lan?("192.0.2.9")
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
        Sesam::Settings.new(store:).store { assert_same store, it }
        [1, "store", Object.new, Sequel.sqlite].each do |store|
            assert_raises(Sesam::Settings::Error) do
                Sesam::Settings.new(store:)
            end
        end
    end

    # Every way in where there is a session (passkeys where a Passkey
    # is given), keys alone where there is none, unless said.
    def test_what_is_accepted
        session = Sesam::Session.new("s" * 40, lifetime: 60)
        assert_equal %w[key password], settings(session:).accept.to_a
        assert_equal %w[key], settings.accept.to_a
        assert_equal %w[password],
                     settings(accept: %w[key password], session:).accept.sign_in
    end

    def test_passkeys_are_accepted_where_a_passkey_is_given
        session = Sesam::Session.new("s" * 40, lifetime: 60)
        passkey = Sesam::Passkey.new("https://app.example.org")
        assert_equal %w[key passkey password],
                     settings(session:, passkey:).accept.to_a
    end

    # Refused as every setting is (Settings::Error), so that rescuing
    # it catches an accept no gate could work with.
    def test_an_accept_naming_nothing_known_is_refused
        [[], ["pin"], %w[key pin]].each do |given|
            error = assert_raises(Sesam::Settings::Error) do
                settings(accept: given)
            end
            assert_match(/\Aaccept: /, error.message)
        end
    end

    # A passkey ends in a session: none to give, no passkey; passkeys
    # not accepted, none either, and one given is refused.
    def test_a_passkey_wants_a_session_and_to_be_accepted
        passkey = Sesam::Passkey.new("https://app.example.org")
        assert_raises(Sesam::Settings::Error) { settings(passkey:) }
        session = Sesam::Session.new("s" * 40, lifetime: 60)
        assert_same passkey, settings(passkey:, session:).passkey
        assert_raises(Sesam::Settings::Error) do
            settings(passkey:, session:, accept: %w[key password])
        end
    end

    # A passkey kept as a proof alone is kept, and wants one given; a
    # proof not offered, or without a session, is refused.
    def test_proofs_are_checked
        assert_empty settings.proofs
        passkey = Sesam::Passkey.new("https://app.example.org")
        session = Sesam::Session.new("s" * 40, lifetime: 60)
        kept = settings(passkey:, session:, accept: %w[password],
                        proofs: %w[passkey])
        assert_same passkey, kept.passkey
        [{ proofs: %w[sms], session: }, { proofs: %w[passkey], session: },
         { proofs: %w[passkey], passkey: }].each do |given|
            assert_raises(Sesam::Settings::Error) { settings(**given) }
        end
    end

    # An app offered wants a Totp; a reset does one of three things to
    # it.
    def test_an_app_wants_its_totp
        session = Sesam::Session.new("s" * 40, lifetime: 60)
        totp = Sesam::Totp.new("t" * 32, issuer: "app")
        assert_same totp, settings(session:, proofs: %w[totp], totp:).totp
        assert_equal "drop_unless_recovery", settings.reset_totp
        [{ proofs: %w[totp], session: }, { reset_totp: "wipe" }].each do |bad|
            assert_raises(Sesam::Settings::Error) { settings(**bad) }
        end
    end

    def test_a_reset_s_effect_and_recovery_are_checked
        assert_equal "keep", settings.reset_passkeys
        assert_raises(Sesam::Settings::Error) { settings(reset_passkeys: "all") }
        refute settings.recovery
        session = Sesam::Session.new("s" * 40, lifetime: 60)
        assert_equal 3600, settings(recovery: true, session:).recovery_for
        assert_raises(Sesam::Settings::Error) { settings(recovery: "yes") }
    end
end
