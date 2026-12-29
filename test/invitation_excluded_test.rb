# frozen_string_literal: true

require "web_support"
require "sesam/web/rack_middleware"
require "sesam/web/roda_plugin"

# The passkeys an invitation's registration excludes, on each front:
# none where its spend drops them (an authenticator holding one named
# there refuses to register, and the very device to register again
# would), the user's where its policy keeps them.
class InvitationExcludedTest < Minitest::Test
    include WebSupport

    # Each front's application, given the Settings and the hooks.
    FRONTS = {
        sinatra: lambda do |settings, hooks|
            app = Class.new(Sinatra::Base) do
                register Sesam::Web::SinatraExtension
                set :host_authorization, { permitted_hosts: [] }
                set :protection, except: :json_csrf
            end
            Sesam::Web::SinatraExtension.bind(app, settings:, hooks:)
        end,
        rack: lambda do |settings, hooks|
            Sesam::Web::RackMiddleware.new(->(_) { [404, {}, []] },
                                           settings:, hooks:)
        end,
        roda: lambda do |settings, hooks|
            Class.new(Roda) do
                plugin(Sesam::Web::RodaPlugin, settings:, hooks:)
            end.freeze.app
        end
    }.freeze

    def setup
        super
        Sesam::Passkeys.new(@store).add("alice", id: "aGVsZA", label: nil,
                                                 public_key: "pk",
                                                 sign_count: 0)
    end

    FRONTS.each_key do |front|
        { invitation: false, recovery: true }.each do |issuer, recovery|
            define_method(:"test_#{issuer}_dropping_them_on_#{front}") do
                assert_empty excluded(front, issuer, :drop, recovery:),
                             "a passkey the spend drops is excluded"
            end

            define_method(:"test_#{issuer}_keeping_them_on_#{front}") do
                assert_equal %w[aGVsZA],
                             excluded(front, issuer, :keep, recovery:)
            end
        end
    end

    private

    # The ids excluded at the challenge of an invitation on `front`, its
    # issuer's policy dropping or keeping the passkeys.
    def excluded(front, issuer, passkeys, recovery:)
        token = users.invite("alice", recovery:)
        got = challenged(built(front, issuer => { passkeys: }), token)
        assert_equal 200, got.status, got.body
        JSON.parse(got.body).dig("data", "excludeCredentials").map { it["id"] }
    end

    def built(front, given)
        set = settings(**given)
        FRONTS[front].call(set, TestHooks.build(set, @told, @profiles).new)
    end

    def challenged(app, token)
        Rack::MockRequest.new(app).post(
            "#{ORIGIN}/session/invite/challenge",
            input: JSON.generate({ token: }),
            "CONTENT_TYPE" => "application/json", "REMOTE_ADDR" => WAN
        )
    end
end
