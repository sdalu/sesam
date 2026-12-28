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
        assert_cross_origin sign_in_from("HTTP_SEC_FETCH_SITE" => "cross-site")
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

    # Without Sec-Fetch-Site, the Origin is judged: none, "null" and
    # one unreadable are refused; the passkeys' origin passes whatever
    # the Host, but only as it is, scheme and port with it.
    def test_without_sec_fetch_site_the_origin_is_judged
        users.password!("alice", PASSWORD)
        assert_cross_origin sign_in_from("HTTP_ORIGIN" => "http://evil.example")
        assert_cross_origin sign_in_from("HTTP_ORIGIN" => "null")
        assert_cross_origin sign_in_from("HTTP_ORIGIN" => "http://a b")
        inside = { "HTTP_HOST" => "internal:9292" }
        assert_equal 200, sign_in_from(**inside, "HTTP_ORIGIN" => ORIGIN)
        ["#{ORIGIN}:8443", "http://#{HOST}"].each do |near|
            assert_cross_origin sign_in_from(**inside, "HTTP_ORIGIN" => near)
        end
    end

    # The whole origin is compared: another port or scheme of the same
    # host is another application, as same-site is; a default port
    # written or not, and the Host's case, change nothing.
    def test_the_whole_origin_is_compared
        users.password!("alice", PASSWORD)
        assert_cross_origin over_http("box:9292", "http://box:8080")
        assert_cross_origin over_http("box:9292", "https://box:9292")
        assert_equal 200, over_http("box:9292", "http://box:9292")
        assert_equal 200, over_http("box", "http://box:80")
        assert_equal 200, over_http("Box.LAN", "http://box.lan")
        assert_equal 200, over_http("[::1]:9292", "http://[::1]:9292")
        assert_cross_origin over_http("", "http://")
    end

    # Behind a proxy, the host and scheme it forwarded, from any peer: a
    # page cannot write them without a preflight. The port is the
    # forwarded host's, not the client's in a Forwarded `for`.
    def test_the_origin_a_proxy_forwarded
        users.password!("alice", PASSWORD)
        hop = 'for="198.51.100.1:47011";host=notes.test;proto=https'
        assert_equal 200, over_http("internal:9292", "https://notes.test",
                                    "HTTP_FORWARDED" => hop)
        named = { "HTTP_X_FORWARDED_HOST" => "notes.test:8443",
                  "HTTP_X_FORWARDED_PROTO" => "https" }
        assert_equal 200, over_http("internal:9292", "https://notes.test:8443",
                                    **named)
        assert_cross_origin over_http("internal:9292", "https://notes.test",
                                      **named)
    end

    # The browser's own verdict stands where it gives one: a proxy that
    # renames the Host does not turn its page into another origin, and
    # an Origin matching does not make a cross-site page this one.
    def test_sec_fetch_site_outweighs_the_origin
        users.password!("alice", PASSWORD)
        assert_equal 200, sign_in_from("HTTP_SEC_FETCH_SITE" => "same-origin",
                                       "HTTP_ORIGIN" => "https://renamed.test")
        assert_cross_origin sign_in_from("HTTP_SEC_FETCH_SITE" => "cross-site",
                                         "HTTP_ORIGIN" => ORIGIN)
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
        @given = { recovery: {} }
        form = { "CONTENT_TYPE" => "application/x-www-form-urlencoded" }
        assert_equal 415, recover(form)
        assert_equal "body_not_said_json", reply["code"]
        assert_equal 202, recover("CONTENT_TYPE" => "")
    end

    private

    # A refusal for another origin, `got` the status answered.
    def assert_cross_origin(got, status = 403)
        assert_refusal(status, "cross_origin", got)
    end

    def recover(headers)
        call(:post, "/session/recover", nil, peer: LAN, **headers)
    end

    def sign_in_from(headers = {}, **more)
        call(:post, "/session/password", { name: "alice", password: PASSWORD },
             **headers, **more)
    end

    # A sign-in over plain http, as a browser sends it there: no
    # Sec-Fetch-Site, the Host and Origin given; the status.
    def over_http(host, origin, **headers)
        body = JSON.generate(name: "alice", password: PASSWORD)
        post("http://#{host.empty? ? "x" : host}/session/password", body,
             from(WAN, "HTTP_HOST" => host, "HTTP_ORIGIN" => origin,
                       "CONTENT_TYPE" => "application/json", **headers))
        last_response.status
    end
end
