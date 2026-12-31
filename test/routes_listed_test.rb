# frozen_string_literal: true

require "route_states"
require "web_support"
require "sesam/web/routes"

# sesam's routes as listed to an application (Web::Routes): all of
# them, whatever the settings, each on where they turn on what it is
# for, as the route itself answers.
class RoutesListedTest < Minitest::Test
    include WebSupport

    Routes = Sesam::Web::Routes
    TOTP = Sesam::Totp.new("t" * 40, issuer: "app")

    # What a route refuses a signed in caller with for its feature being
    # off, and what one waiting on another call finds: nothing waiting.
    OFF = /_off\z|\Apassword_elsewhere\z/
    NOTHING = %w[pending_closed invitation_closed totp_none].freeze
    BODY = { password: "a long new password", credential: { id: "x" },
             current: PASSWORD }.freeze

    def on(**given)
        Routes.of(settings(**given)).select(&:on?).map { [it.verb, it.path] }
    end

    def off(**given)
        Routes.of(settings(**given)).reject(&:on?).map { [it.verb, it.path] }
    end

    def test_every_route_is_listed_whatever_the_settings
        served = Sesam::Web::SETS.flat_map { it::ROUTES }.map do |route|
            [route.verb.to_s.upcase, route.path, route.open]
        end
        [{}, { sign_in: [], session: nil, passkey: nil, fresh_for: nil }]
            .each do |given|
            rows = Routes.of(settings(**given))
                         .map { [it.verb, it.path, it.open?] }
            assert_equal served - OWN, rows
        end
    end

    # A user's own keys' and sessions': the application's paths where
    # own_keys and own_sessions are not said, so none of sesam's then.
    KEYS = [["GET", "/keys", false], ["POST", "/keys", false],
            ["DELETE", "/keys/:id", false]].freeze
    SESSIONS = [["GET", "/sessions", false],
                ["DELETE", "/sessions/:id", false]].freeze
    OWN = (KEYS + SESSIONS).freeze

    def test_the_keys_routes_are_listed_with_their_setting_alone
        listed = lambda do |**given|
            Routes.of(settings(**given)).select(&:on?)
                  .map { [it.verb, it.path, it.open?] }
        end
        assert_equal KEYS, listed.call(own_keys: true) - listed.call
        assert_equal SESSIONS, listed.call(own_sessions: true) - listed.call
    end

    def test_with_every_kind_given_every_route_is_on
        assert_empty off(recovery: {}, second: %w[totp passkey code],
                         totp: TOTP, own_keys: true, own_sessions: true)
    end

    # Keys alone: who is calling, and a sign-out that drops nothing.
    def test_with_keys_alone_two_routes_are_on
        assert_equal [["GET", "/session"], ["DELETE", "/session"]],
                     on(sign_in: [], session: nil, passkey: nil,
                        fresh_for: nil)
    end

    # The settings a route's answers are held against its listing under.
    GIVEN = {
        passwords_alone: { sign_in: %w[password], passkey: nil },
        passkeys_alone: { sign_in: %w[passkey] },
        both: {},
        passwords_asked: { passwords: :asked },
        an_app_second: { sign_in: %w[password], second: %w[totp],
                         totp: TOTP, passkey: nil },
        a_passkey_second: { sign_in: %w[password], second: %w[passkey],
                            recovery: {} },
        a_passkey_confirming: { sign_in: %w[password],
                                confirm_only: %w[passkey] },
        recovery: { recovery: {} },
        keys_of_their_own: { own_keys: true },
        sessions_of_their_own: { own_sessions: true }
    }.freeze

    # Each route off refuses a user signed in as off, or finds nothing;
    # each route on never says it is off.
    GIVEN.each do |name, given|
        define_method("test_routes_answer_as_listed_with_#{name}") do
            @given = given
            if given.key?(:recovery)
                hooks.define_method(:reachable?) { |*| true }
                hooks.define_method(:send_invitation) { |*| true }
            end
            Routes.of(app.test_settings).each { answered(it) }
        end
    end

    def test_what_is_no_settings_is_refused
        assert_raises(ArgumentError) { Routes.of(nil) }
    end

    private

    def answered(route)
        call(route.verb.downcase, route.path.sub(":id", "7"),
             (BODY unless route.verb == "GET"), **cookie_env("alice"))
        code = reply["code"].to_s
        said = "#{route} answers #{code}"
        return refute_match(OFF, code, said) if route.on?
        assert(OFF.match?(code) || NOTHING.include?(code), said)
    end
end
