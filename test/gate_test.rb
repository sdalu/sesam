# frozen_string_literal: true

require "web_support"

# The gate as a caller meets it, through an application: the LAN in,
# the WAN refused with a JSON 401 saying the ways past it, a key or a
# session admitting, failures counted.
class GateTest < Minitest::Test
    include WebSupport

    def test_a_lan_peer_is_admitted
        assert_equal 200, call(:get, "/secret", peer: LAN)
        assert_equal "lan:#{LAN}", reply.dig("data", "who")
    end

    def test_a_wan_peer_is_refused_with_the_ways_in
        assert_equal 401, call(:get, "/secret")
        assert_equal "sign_in_required", reply["code"]
        assert_match(/Bearer/, reply["error"])
        assert_equal 'Bearer realm="app"',
                     last_response.headers["WWW-Authenticate"]
        assert_equal "password passkey",
                     last_response.headers["X-App-Sign-In"]
    end

    # A route asking for a user, called by a caller admitted who is
    # none (a LAN peer): refused, not a 500.
    def test_a_route_asking_for_a_user_refuses_a_lan_peer
        @app = TestApp.plain(settings, @told, @profiles) do
            post("/open") { sesam.answer({ name: sesam.fresh! }) }
        end
        assert_equal 403, call(:post, "/open", peer: LAN)
        assert_equal "user_required", reply["code"]
    end

    # Keys alone: no browser signs in, and the header says none.
    def test_the_ways_in_are_those_accepted
        @given = { sign_in: [], passkey: nil }
        call(:get, "/secret")
        assert_equal "", last_response.headers["X-App-Sign-In"]
    end

    def test_a_key_admits_a_wan_peer
        assert_equal 200, call(:get, "/secret",
                               "HTTP_AUTHORIZATION" => "Bearer #{ALICE}")
        assert_equal "alice", reply.dig("data", "who")
    end

    # The session is set for the cookie path, Secure and HttpOnly, and holds
    # the name, never the password.
    def test_a_password_signs_in_for_the_cookie_path
        named = Sesam::Session.new(SECRET, lifetime: 3600,
                                           cookie: "app_session",
                                           ceremony: "app_ceremony")
        @given = { cookie_path: "/app", session: named }
        assert_equal 200, signed_in_as_alice
        cookie = last_response.headers["Set-Cookie"]
        assert_match(%r{\Aapp_session=.*path=/app;.*secure.*httponly}i,
                     cookie)
        refute_includes cookie, "long"
    end

    # Wrong, or no such user: one answer; five failures, and the name
    # waits, the right password too.
    def test_failed_passwords_are_counted
        users.password!("alice", PASSWORD)
        assert_equal 403, sign_in("wrong password!!")
        assert_equal "sign_in_refused", reply["code"]
        assert_equal 403, sign_in(PASSWORD, name: "carol")
        assert_equal "sign_in_refused", reply["code"]
        4.times { sign_in("wrong password!!") }
        assert_refusal 429, "too_many_tries", sign_in(PASSWORD)
    end

    # Counted by name and address together: a guesser elsewhere does not
    # keep alice out.
    def test_a_name_is_never_locked_out_from_everywhere
        users.password!("alice", PASSWORD)
        5.times { sign_in("wrong password!!") }
        assert_equal 429, sign_in(PASSWORD)
        assert_equal "too_many_tries", reply["code"]
        assert_equal 200, sign_in(PASSWORD, peer: "198.51.100.9")
    end

    def test_passwords_not_accepted_are_not_offered
        @given = { sign_in: %w[passkey] }
        users.password!("alice", PASSWORD)
        assert_equal 404, sign_in(PASSWORD)
        assert_equal "password_off", reply["code"]
        assert_equal "passwords are not offered here", reply["error"]
    end

    # A body is JSON, said so: a page elsewhere can make a browser post
    # text/plain without a preflight, application/json only after one.
    def test_a_body_not_said_json_is_refused
        users.password!("alice", PASSWORD)
        assert_equal 415, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD },
                               "CONTENT_TYPE" => "text/plain")
        assert_equal "body_not_said_json", reply["code"]
        assert_nil last_response.headers["Set-Cookie"]
    end

    # A refusal is an answer, not a server error: nothing is dumped on
    # the server's output, and no development exception page replaces
    # it.
    def test_a_refusal_is_no_server_error
        app.set :dump_errors, true
        app.set :show_exceptions, true
        assert_equal 401, call(:get, "/secret")
        assert_equal "sign_in_required", reply["code"]
        assert_match(/Bearer/, reply["error"])
        assert_empty last_request.env["rack.errors"].string
    end

    private

    def sign_in(password, name: "alice", peer: WAN)
        call(:post, "/session/password", { name:, password: }, peer:)
    end
end
