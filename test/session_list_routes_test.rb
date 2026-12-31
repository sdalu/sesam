# frozen_string_literal: true

require "three_fronts"
require "sessions_kept"

# A user's sessions where the application keeps them (own_sessions):
# listed, and one ended alone.
class SessionListRoutesTest < Minitest::Test
    include SessionsKept

    def test_each_is_listed_the_caller_s_own_said
        listed = list(@here)
        assert_equal([["Desk/2.0", true], [PHONE, false]],
                     listed.map { it.values_at("agent", "current") })
        assert_equal(%w[password password], listed.map { it["how"] })
        assert(listed.all? { it["expires_at"] > it["created_at"] })
    end

    def test_one_ended_is_ended_alone_and_told
        id = list(@here).last["id"]
        assert_equal 200, ended(id, @here)
        assert_equal [:notify, "alice", :session_ended], @told.last
        assert_equal([401, 200], [@phone, @here].map { secret(it) })
        assert_equal 1, list(@here).size
    end

    def test_the_caller_s_own_ended_drops_its_cookie
        id = list(@here).first["id"]
        assert_equal 200, ended(id, @here)
        assert_match(/\A__Host-sesam_session=;/, last_response["set-cookie"])
        assert_equal([401, 200], [@here, @phone].map { secret(it) })
    end

    def test_none_is_ended_unconfirmed_nor_another_s
        id = list(@here).last["id"]
        assert_refusal 403, "confirmation_required",
                       call(:delete, "/sessions/#{id}", {}, **@here)
        users.password!("bruno", PASSWORD)
        bruno = signed("Desk", "bruno")
        assert_refusal 404, "session_unknown", ended(id, bruno)
        assert_equal 200, secret(@phone)
    end

    def test_a_key_neither_lists_nor_ends_them
        key = { "HTTP_AUTHORIZATION" => "Bearer #{ALICE}" }
        clear_cookies
        assert_refusal 403, "session_required", call(:get, "/sessions", **key)
        assert_refusal 403, "session_required", ended("x", key)
    end

    # One acting as alice shows in her list, by whom, and ends none.
    def test_a_session_given_for_her_is_listed_and_ends_none
        call(:post, "/link/alice", {}, **@here)
        token = reply.dig("data", "token")
        clear_cookies
        call(:post, "/session/link", { token: }, "HTTP_USER_AGENT" => "L")
        link = held
        assert_equal %w[link alice], list(@here).last.values_at("how", "by")
        assert_equal 3, list(link).size
        assert_refusal 403, "proof_required", ended("x", link)
    end

    # Whatever case the application names the giver in.
    def test_a_giver_is_kept_as_their_name_is
        app.post("/as-alice") { sesam.sign_in("alice", how: "as", by: "BRUNO") }
        call(:post, "/as-alice", {}, **@here)
        assert_equal "bruno", users.sessions_of("alice").last.by
        users.end_sessions!("bruno")
        assert_equal %w[password], users.sessions_of("alice").map(&:how)
    end
end

# The setting off, on, and turned.
class SessionListOffTest < Minitest::Test
    include ThreeFronts

    OWN = ->(*) { [200, {}, ["mine"]] }

    def test_without_the_setting_the_paths_are_the_application_s
        on_fronts(OWN) do |front|
            assert_equal %w[mine mine], answers, front
            assert_equal 0, @store.count(:user_sessions), front
        end
        on_fronts(OWN, own_sessions: true) do |front|
            assert_equal %w[data session_unknown], answers, front
        end
    end

    # A session ended alone must not come back with the setting, nor one
    # given before be let in with no row to end.
    def test_a_cookie_of_the_other_setting_is_no_session
        [true, false].each do |own_sessions|
            setup
            @app = built(settings(own_sessions:), [])
            cookie = signed_in[/\A[^;]*/]
            assert_equal 200, asked(cookie)
            @app = built(settings(own_sessions: !own_sessions), [])
            assert_equal 401, asked(cookie)
        end
    end

    def test_it_wants_a_session
        error = assert_raises(Sesam::Settings::Error) do
            settings(own_sessions: true, session: nil, sign_in: [],
                     passkey: nil, fresh_for: nil)
        end
        assert_match(/own_sessions: true, and there is no/, error.message)
    end

    private

    def built(settings, _)
        ThreeFronts.rack(OWN, { settings:, hooks: Sesam::Web::Hooks.new })
    end

    def asked(cookie) = call("GET", "/x", "HTTP_COOKIE" => cookie).status

    def answers
        cookie = signed_in[/\A[^;]*/]
        [%w[GET /sessions], %w[DELETE /sessions/x]].map do |verb, path|
            got = call(verb, path, ({} unless verb == "GET"),
                       "HTTP_COOKIE" => cookie).body
            next got if got == "mine"
            JSON.parse(got).then { it["code"] || it.keys.first }
        end
    end
end
