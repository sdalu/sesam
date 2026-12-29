# frozen_string_literal: true

require "test_helper"

# The cookies are named __Host- unless the application names them: a
# browser keeps a cookie of such a name only where it is Secure, of the
# path / and of no Domain, so that a sibling subdomain can plant none.
# Under any other path it drops it, so a __Host- name there is refused:
# by the Session, and when the Settings is made.
class SessionHostNameTest < Minitest::Test
    GENS = Sesam::Users::Gens.new(sessions: "S" * 16, given: "G" * 16,
                                  ways: "W" * 16)
    OWN = { cookie: "app_session", ceremony: "app_ceremony" }.freeze

    # Names of which one at the least is a __Host- one, in any case, as
    # a browser reads it.
    HOST_ONLY = [{}, OWN.slice(:cookie), OWN.slice(:ceremony),
                 { **OWN, cookie: "__host-app" },
                 { **OWN, ceremony: "__HOST-app" }].freeze

    def session(**) = Sesam::Session.new("s" * 40, lifetime: 3600, **)

    def settings(cookie_path, **names)
        Sesam::Settings.new(
            store: ->(&block) { block.call(TestStore.fresh) },
            api_keys: true, proxies: [], cookie_path:,
            session: session(**names), fresh_for: 60
        )
    end

    def test_the_defaults_are_host_names
        assert_equal %w[__Host-sesam_session __Host-sesam_ceremony],
                     [session.cookie, session.ceremony]
        assert_equal "/", settings("/").cookie_path
    end

    def test_a_host_name_under_another_path_is_refused
        HOST_ONLY.each do |names|
            given(session(**names)).each do |make|
                error = assert_raises(ArgumentError, names.inspect) do
                    make["/app"]
                end
                assert_match(/\Acookie_path: .*__host-/i, error.message)
                make["/"]
            end
        end
    end

    # The message says what to do, and what it costs.
    def test_a_host_name_under_another_path_is_refused_at_boot
        HOST_ONLY.each do |names|
            error = assert_raises(Sesam::Settings::Error, names.inspect) do
                settings("/app", **names)
            end
            assert_match(/\Acookie_path: .*cookie: and ceremony:.*sibling/,
                         error.message)
        end
    end

    def test_names_of_the_application_s_own_take_any_path
        %w[app __Secure-app x__Host-app].each do |name|
            names = { cookie: name, ceremony: "#{name}-ceremony" }
            given(session(**names)).each { it["/app"] }
            assert_equal "/app", settings("/app", **names).cookie_path
        end
    end

    private

    # Each call of `session` that takes a cookie path.
    def given(session)
        held = { how: "password", gens: GENS }
        [->(path) { session.cookie_for("ann", path, **held) },
         ->(path) { session.ceremony_for("abc", path, 300) },
         ->(path) { session.forget(path) },
         ->(path) { session.held_from({}, path) }]
    end
end
