# frozen_string_literal: true

require "web_support"

# Writes a browser makes for a page elsewhere, as same_origin! meets
# them: by Sec-Fetch-Site over https, by Origin over plain http, a
# program with neither passing; and a body said to be a form refused
# even empty.
class OriginTest < Minitest::Test
    include WebSupport

    # A write a browser makes for another origin's page is refused, open
    # route or not; a program sends neither header and passes.
    def test_a_write_from_another_origin_is_refused
        users.password!("alice", PASSWORD)
        assert_equal 403, sign_in_from("HTTP_SEC_FETCH_SITE" => "cross-site")
        assert_equal "a write from another origin is refused", reply["error"]
        assert_nil last_response.headers["Set-Cookie"]
        cross = { "HTTP_SEC_FETCH_SITE" => "cross-site" }
        assert_equal 200, call(:get, "/secret", peer: LAN, **cross)
        assert_equal 200, sign_in_from({})
    end

    # A sibling under the same domain is another application.
    def test_a_same_site_write_is_refused
        users.password!("alice", PASSWORD)
        assert_equal 403, sign_in_from("HTTP_SEC_FETCH_SITE" => "same-site")
        assert_equal "cross_origin", reply["code"]
        assert_equal 200, sign_in_from("HTTP_SEC_FETCH_SITE" => "same-origin")
        assert_equal 200, sign_in_from("HTTP_SEC_FETCH_SITE" => "none")
    end

    # Over plain http a browser sends no Sec-Fetch-Site: its Origin is
    # judged, against the request's Host, the host a proxy forwarded,
    # and the passkeys' origin; any port.
    def test_over_http_the_origin_is_judged
        users.password!("alice", PASSWORD)
        assert_equal 403, sign_in_from("HTTP_ORIGIN" => "http://evil.example")
        assert_equal 403, sign_in_from("HTTP_ORIGIN" => "null")
        assert_equal 403, sign_in_from("HTTP_ORIGIN" => "http://a b")
        assert_equal 200, sign_in_from("HTTP_ORIGIN" => "http://#{HOST}:8080")
        assert_equal 200, sign_in_from("HTTP_HOST" => "internal:9292",
                                       "HTTP_ORIGIN" => ORIGIN)
        assert_equal 200, sign_in_from("HTTP_HOST" => "internal:9292",
                                       "HTTP_X_FORWARDED_HOST" => "notes.test",
                                       "HTTP_ORIGIN" => "http://notes.test")
    end

    # The browser's own verdict stands where it gives one: a proxy that
    # renames the Host does not turn its page into another origin.
    def test_sec_fetch_site_outweighs_the_origin
        users.password!("alice", PASSWORD)
        assert_equal 200, sign_in_from("HTTP_SEC_FETCH_SITE" => "same-origin",
                                       "HTTP_ORIGIN" => "https://renamed.test")
    end

    # The LAN, which shows no credential, is guarded alike.
    def test_a_lan_write_from_another_origin_is_refused
        elsewhere = { "HTTP_ORIGIN" => "http://evil.example" }
        assert_equal 403, recover(elsewhere)
        assert_equal "cross_origin", reply["code"]
    end

    # An empty body said to be a form is a form, refused before the
    # route reads it; one said to be nothing (curl -X POST) passes.
    def test_an_empty_form_is_refused
        @given = { recovery: true }
        form = { "CONTENT_TYPE" => "application/x-www-form-urlencoded" }
        assert_equal 415, recover(form)
        assert_equal "body_not_said_json", reply["code"]
        assert_equal 202, recover("CONTENT_TYPE" => "")
    end

    private

    def recover(headers)
        call(:post, "/session/recover", nil, peer: LAN, **headers)
    end

    def sign_in_from(headers)
        call(:post, "/session/password", { name: "alice", password: PASSWORD },
             **headers)
    end
end
