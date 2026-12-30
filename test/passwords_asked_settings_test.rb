# frozen_string_literal: true

require "passwords_asked_support"

# The setting `passwords`: what it wants of the others, and of the hooks.
class PasswordsAskedSettingsTest < Minitest::Test
    include WebSupport

    ASKED = { passwords: :asked }.freeze
    ALONE = { **ASKED, sign_in: %w[password], passkey: nil }.freeze
    REFUSED = {
        /passwords: one of kept, asked/ => { passwords: :ldap },
        /passwords: asked, and sign_in names no password/ =>
            { **ASKED, sign_in: %w[passkey] },
        /invitation: given, and sign_in names passwords alone/ =>
            { **ALONE, invitation: {} },
        /recovery: given, and sign_in names passwords alone/ =>
            { **ALONE, recovery: {} },
        /recovery: given, and passwords are asked, second naming passkey/ =>
            { **ASKED, second: %w[passkey], recovery: {} },
        /password_on_passkey: given, and passwords are asked/ =>
            { **ASKED, invitation: { password_on_passkey: :drop } }
    }.freeze

    def test_kept_unless_said
        refute_predicate settings, :passwords_asked?
        assert_predicate settings(**ASKED), :passwords_asked?
    end

    def test_what_would_do_nothing_is_refused
        REFUSED.each do |said, given|
            failed = assert_raises(Sesam::Settings::Error, said.inspect) do
                settings(**given)
            end
            assert_match said, failed.message
        end
    end

    # Nothing to set by one: none is wanted, and one kept from before
    # opens nothing.
    def test_passwords_alone_want_no_invitation
        assert_nil settings(**ALONE).invitation
        hooks = Class.new(Sesam::Web::Hooks) do
            def check_password(*) = :wrong
        end
        endpoint(settings(**ALONE), hooks.new)
    end

    def test_the_hook_is_wanted_where_asked_and_only_there
        assert_match(/passwords are asked: the hooks define no check_password/,
                     refused(settings(**ASKED), Sesam::Web::Hooks.new))
        hooks = Class.new(Sesam::Web::Hooks) do
            def check_password(_ctx, _name, _password) = :right
        end
        assert_match(/passwords are kept: the hooks' check_password would/,
                     refused(settings, hooks.new))
    end

    private

    def endpoint(settings, hooks)
        Sesam::Web::Endpoint.new(settings:, hooks:)
    end

    def refused(...)
        assert_raises(Sesam::Web::BindError) { endpoint(...) }.message
    end
end
