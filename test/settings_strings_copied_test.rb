# frozen_string_literal: true

require "test_helper"

# A String given to the settings is copied and frozen where it is
# taken: the caller changing theirs afterwards changes nothing sesam
# holds, and what sesam holds cannot be changed through it.
class SettingsStringsCopiedTest < Minitest::Test
    STORE = ->(&block) { block.call(TestStore.fresh) }
    SECRET = "s" * 40
    SESSION = Sesam::Session.new(SECRET, lifetime: 60, marked_for: 60,
                                         cookie: "s", ceremony: "c")

    def settings(**)
        Sesam::Settings.new(store: STORE, session: SESSION, fresh_for: 60,
                            proxies: [],
                            invitation: { sessions: :end }, **)
    end

    def test_a_string_given_to_the_settings_changes_nothing_after
        given = { app: +"shop", cookie_path: +"/app" }
        ways = [+"password"]
        made = settings(sign_in: ways, **given)
        [*given.values, *ways].each { it << "x" }
        held = [made.app, made.cookie_path, *made.sign_in]
        assert_equal %w[shop /app password], held,
                     "a string given changed what the settings hold"
        assert held.all?(&:frozen?), "a string held is not frozen"
    end

    def test_a_cookie_s_name_given_changes_nothing_after
        cookie = +"shop_session"
        ceremony = +"shop_ceremony"
        session = Sesam::Session.new(SECRET, lifetime: 60, marked_for: 60,
                                             cookie:, ceremony:)
        [cookie, ceremony].each { it << "x" }
        assert_equal %w[shop_session shop_ceremony],
                     [session.cookie, session.ceremony],
                     "a cookie's name given changed the session's"
    end
end
