# frozen_string_literal: true

require "web_support"

# Behind a trusted proxy, an X-Forwarded-For with no Forwarded, or one
# naming another client than Forwarded, says the proxy may have passed
# the client's own Forwarded through: the client counted is then not
# known. What counts failures by address refuses it (400
# forwarded_conflict) before counting, once the body is read (one that
# is no JSON object is refused 422 body_not_object first), so that a
# guesser writing a new Forwarded each try is never counted apart from
# their own address; what counts no address serves its credential.
class ForwardedConflictTest < Minitest::Test
    include WebSupport

    PROXY = "127.0.0.1"

    def setup
        super
        @given = { lan: [], proxies: [PROXY] }
        users.password!("alice", PASSWORD)
    end

    def test_a_conflicting_sign_in_is_refused_unchecked_and_uncounted
        assert_equal 400, sign_in("wrong password!", "for=#{WAN}",
                                  "198.51.100.7")
        assert_equal "forwarded_conflict", reply["code"]
        assert_equal 0, app.test_settings.throttle.size
    end

    def test_a_malformed_rightmost_element_is_a_conflict
        assert_equal 400, sign_in("wrong password!", "for=\"x", nil)
        assert_equal "forwarded_conflict", reply["code"]
        assert_equal 0, app.test_settings.throttle.size
    end

    def test_x_forwarded_for_alone_is_a_conflict
        assert_equal 400, sign_in(PASSWORD, nil, WAN)
        assert_equal "forwarded_conflict", reply["code"]
        assert_equal 0, app.test_settings.throttle.size
    end

    # Two headers agreeing on no address name no client to count.
    def test_both_naming_no_address_is_a_conflict
        assert_refusal 400, "forwarded_conflict",
                       sign_in("wrong password!", "for=unknown", "unknown")
        assert_equal 0, app.test_settings.throttle.size
    end

    # The same client in both: the sign-in checked, a wrong password
    # counted, a right one admitted.
    def test_agreeing_headers_proceed
        assert_refusal 403, "sign_in_refused",
                       sign_in("wrong password!", "for=#{WAN}", WAN)
        refute_equal 0, app.test_settings.throttle.size
        assert_equal 200, sign_in(PASSWORD, "for=#{WAN}", WAN)
    end

    # A hop's port names no other client: Forwarded's node drops it,
    # and X-Forwarded-For's hop is read the same way.
    def test_a_port_in_x_forwarded_for_is_the_same_client
        assert_equal 200, sign_in(PASSWORD, "for=#{WAN}", "#{WAN}:4711")
        assert_equal 200, sign_in(PASSWORD, "for=\"[2001:db8::7]\"",
                                  "[2001:db8::7]:4711")
    end

    def test_a_session_counting_no_address_is_served_under_conflict
        status = call(:get, "/session", peer: PROXY,
                                        "HTTP_FORWARDED" => "for=#{WAN}",
                                        "HTTP_X_FORWARDED_FOR" =>
                                            "198.51.100.7",
                                        **cookie_env("alice"))
        assert_equal 200, status
    end

    private

    # A sign-in as alice through the proxy, with the headers given (nil
    # for none).
    def sign_in(password, forwarded, x_forwarded_for)
        headers = { "HTTP_FORWARDED" => forwarded,
                    "HTTP_X_FORWARDED_FOR" => x_forwarded_for }.compact
        call(:post, "/session/password", { name: "alice", password: },
             peer: PROXY, **headers)
    end
end
