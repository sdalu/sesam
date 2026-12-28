# frozen_string_literal: true

require "web_support"

# A hook run by the outbox reads where the request came from, never
# its body nor a credential it bore: the event carries a Request of
# its own whose env is the request's allowlisted, so no password, key
# or cookie survives the answer in a queued closure, nor the caller
# the gate admitted. The route's own request is left as it was.
class OutboxNoBodyTest < Minitest::Test
    include WebSupport

    NEW = "a new long enough password"

    # What a hook's env may hold (README, "after the answer"): the
    # request's own keys that say where it came from and how, the empty
    # input, and what sesam keeps there once the hook reads it.
    KEPT = %w[REQUEST_METHOD SCRIPT_NAME PATH_INFO QUERY_STRING SERVER_NAME
              SERVER_PORT HTTP_HOST rack.url_scheme HTTPS REMOTE_ADDR
              HTTP_FORWARDED HTTP_X_FORWARDED_FOR HTTP_X_FORWARDED_HOST
              HTTP_X_FORWARDED_PROTO HTTP_X_FORWARDED_SSL
              HTTP_X_FORWARDED_SCHEME HTTP_X_FORWARDED_PORT HTTP_ACCEPT_LANGUAGE
              HTTP_USER_AGENT rack.errors rack.logger rack.input sesam.request
              sesam.body].freeze

    # What the hook given `ctx` finds of the request, told `kind`.
    def self.seen(ctx, kind)
        env = ctx.request.env
        { kind:, input: ctx.request.body.read, env: env.inspect,
          keys: env.keys, host: env["HTTP_HOST"],
          url: ctx.request.base_url, errors: env.key?("rack.errors"),
          **refused(ctx.api) }
    end

    # What reading the Api's body and caller raises.
    def self.refused(api)
        { body: raised { api.body }, who: raised { api.who } }
    end

    def self.raised
        yield
    rescue Sesam::Error => e
        e.message
    end

    # notify writing down what it finds of the request.
    def app
        @app ||= super.tap do |built|
            seen = @seen = []
            built.test_hooks.define_method(:notify) do |ctx, _name, kind, **|
                seen << OutboxNoBodyTest.seen(ctx, kind)
            end
        end
    end

    def test_a_queued_hook_finds_no_body
        seen = password_changed
        assert_match(/api\.body .*outbox/, seen[:body],
                     "the hook read the body")
        assert_equal "", seen[:input], "the hook read the input"
        refute_includes seen[:env], NEW, "the new password is in its env"
        refute_includes seen[:env], PASSWORD, "the password is in its env"
        assert_equal HOST, seen[:host], "the hook lost the request's env"
    end

    # The hook runs on a Request of its own, its env the request's
    # allowlisted: no credential the request bore, no cookie, no
    # caller admitted.
    def test_a_queued_hook_finds_no_credential
        seen = password_changed("HTTP_AUTHORIZATION" => "Basic c2VjcmV0")
        refute_includes seen[:keys], "HTTP_AUTHORIZATION",
                        "the hook found the Authorization header"
        refute_includes seen[:keys], "HTTP_COOKIE", "the hook found the cookie"
        assert_match(/api\.who .*outbox/, seen[:who],
                     "the hook found the request's caller")
        assert_empty seen[:keys] - KEPT, "the hook's env is not the allowlist"
    end

    # A link a hook builds is the request's own: behind a proxy that
    # ends TLS and says so by X-Forwarded-Ssl (or -Scheme, -Port), the
    # request comes in as http and the hook's base URL is still https;
    # and its env holds the error stream Rack requires.
    def test_a_queued_hook_builds_the_request_s_url
        seen = changed_through_tls_proxy
        assert_match %r{\Ahttps://}, seen[:url], "the hook lost the scheme"
        assert seen[:errors], "the hook's env has no rack.errors"
    end

    private

    # alice's password changed by a request as a proxy that ends TLS
    # forwards it: in as http, X-Forwarded-Ssl on, her cookie passed
    # on. What the hook told :password_set found.
    def changed_through_tls_proxy
        users.password!("alice", PASSWORD)
        body = JSON.generate({ current: PASSWORD, password: NEW })
        put "http://#{HOST}/session/password", body, through_tls_proxy
        app.test_settings.outbox.drain
        assert_equal 200, last_response.status
        @seen.find { it[:kind] == :password_set } or flunk "not told"
    end

    # The env such a proxy hands on: JSON, X-Forwarded-Ssl, the cookie.
    def through_tls_proxy
        from(WAN, "CONTENT_TYPE" => "application/json",
                  "HTTP_X_FORWARDED_SSL" => "on", **cookie_env("alice"))
    end

    # alice's password changed, with `headers`: what the hook told
    # :password_set found.
    def password_changed(**headers)
        signed_in_as_alice
        assert_equal 200, call(:put, "/session/password",
                               { current: PASSWORD, password: NEW }, **headers)
        @seen.find { it[:kind] == :password_set } or flunk "not told"
    end
end
