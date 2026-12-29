# frozen_string_literal: true

require "sign_in_by_address_support"
require "sesam/web/rack_middleware"
require "sesam/web/roda_plugin"

# The setting sign_in_named: refused where nothing would read it, and
# wanting the application's own `named`; and served by every front.
class SignInByAddressSettingsTest < Minitest::Test
    include SignInByAddressSupport

    class Known < Sesam::Web::Hooks
        def named(_ctx, text) = ("alice" if text == "alice@example.org")
    end

    FRONTS = {
        sinatra: lambda do |given|
            app = Class.new(Sinatra::Base) do
                register Sesam::Web::SinatraExtension
                set :host_authorization, { permitted_hosts: [] }
                set :protection, except: :json_csrf
            end
            Sesam::Web::SinatraExtension.bind(app, **given)
        end,
        rack: lambda do |given|
            Rack::Builder.app do
                use(Sesam::Web::RackMiddleware, **given)
                run ->(_env) { [200, {}, []] }
            end
        end,
        roda: lambda do |given|
            Class.new(Roda) do
                plugin(Sesam::Web::RodaPlugin, **given)
                route { |_r| "" }
            end.freeze.app
        end
    }.freeze

    FRONTS.each do |name, front|
        define_method("test_#{name}_signs_an_address_in") do
            app = front.call({ settings: named, hooks: Known.new })
            answer = Rack::MockRequest.new(app).post(
                "https://#{HOST}/session/password",
                input: JSON.generate({ name: MAIL, password: PASSWORD }),
                "CONTENT_TYPE" => "application/json", "REMOTE_ADDR" => WAN
            )
            assert_equal [200, "alice"],
                         [answer.status,
                          JSON.parse(answer.body).dig("data", "name")]
        end
    end

    def test_off_unless_given
        refute_predicate settings, :sign_in_named?
        assert_predicate named, :sign_in_named?
    end

    def test_neither_true_nor_false_is_refused
        ["true", nil, 1].each do |given|
            assert_said(/sign_in_named: one of true, false/) do
                settings(sign_in_named: given)
            end
        end
    end

    def test_where_no_password_signs_in_it_is_refused
        assert_said(/sign_in_named: .*sign_in names no password/) do
            settings(sign_in_named: true, sign_in: %w[passkey])
        end
    end

    def test_it_wants_the_application_s_own_hook
        assert_bind(/sign_in_named is true: the hooks define no named/,
                    settings: named)
    end

    def test_a_hook_neither_reads_is_refused
        assert_bind(/recovery is off.*sign_in_named is false.*named/,
                    settings:, hooks: Known.new)
    end

    private

    def named = settings(sign_in_named: true)

    def assert_said(said, &)
        assert_match said, assert_raises(Sesam::Settings::Error, &).message
    end

    def assert_bind(said, **given)
        failed = assert_raises(Sesam::Web::BindError) do
            FRONTS[:rack].call(given).call({})
        end
        assert_match said, failed.message
    end
end
