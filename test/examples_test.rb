# frozen_string_literal: true

require "json"
require "minitest/mock"
require "openssl"
require "rack"
require "rack/protection"
require "rack/test"
require "stringio"

require "test_helper"
require_relative "../examples/support"
# fake_client reaches for Forwardable without requiring it.
require "forwardable"
require "webauthn/fake_client"

# The examples under examples/, each booted from its config.ru as
# rackup would (Rack::Builder.parse_file) and walked along its main
# path, so that none drifts from what sesam does: an example broken is
# a test red. Each runs on the store the suite runs on (SESAM_STORE,
# which the examples read too) unless it names its own. What an
# example prints (its mails, a key minted at boot) is kept in @said,
# not on the suite's output.
module ExampleRun
    include Rack::Test::Methods
    include RefusalAssertion

    ROOT = File.expand_path("../examples", __dir__)

    # Where the examples are reached: the host of APP_URL's fallback,
    # the one each permits (host_authorization).
    HOST = "app.example.org"

    # The examples' fallbacks are opt-in (SesamExample.given): set
    # here, where each boots on them, unless a test unsets it.
    def setup
        @said = StringIO.new
        @output = $stdout
        $stdout = @said
        @example = ENV.fetch("SESAM_EXAMPLE", nil)
        ENV["SESAM_EXAMPLE"] = "1"
    end

    # What the outbox still runs is printed into @said too.
    def teardown
        drain if app
        $stdout = @output
        ENV["SESAM_EXAMPLE"] = @example
    end

    # The application examples/NAME/config.ru runs.
    def boot(name)
        @app = Rack::Builder.parse_file(File.join(ROOT, name, "config.ru"))
    end

    attr_reader :app

    # A call as a browser makes it over https; the status, once what it
    # delivered to the outbox ran.
    def call(verb, path, body = nil, host: HOST, **headers)
        send(verb, "https://#{host}#{path}", body && JSON.generate(body),
             { "CONTENT_TYPE" => "application/json" }.merge(headers))
        drain
        last_response.status
    end

    def drain = endpoint.settings.outbox.drain

    # The Endpoint config.ru bound the example's application with: a
    # Sinatra class's, or the Roda class's its host check fronts
    # (examples/roda).
    def endpoint
        return Sesam::Web::SinatraExtension.endpoint(served.settings) unless
            app.is_a?(Rack::Protection::HostAuthorization)
        Sesam::Web::RodaPlugin.endpoint(roda)
    end

    # The application config.ru runs at "/": the one it booted, or the
    # one its `map` falls back to (examples/recovery, its link's page
    # mounted beside it), which Rack::URLMap holds as its last entry.
    def served
        return app unless app.is_a?(Rack::URLMap)
        app.instance_variable_get(:@mapping).find { it[1].empty? }.last
    end

    # The Roda class examples/roda runs, behind its host check (its
    # reader, Rack::Protection::Base#app).
    def roda = app.app

    def reply = JSON.parse(last_response.body)

    # The password an example gives alice at boot, its example-only
    # fallback (ALICE_PASSWORD unset).
    def password = SesamExample.secret("ALICE_PASSWORD")

    def signed_in_as_alice
        call(:post, "/session/password", { name: "alice", password: })
    end

    # The block run with a database to keep (SESAM_DATABASE_URL, an
    # SQLite file in a directory of its own), so that an example booted
    # without SESAM_EXAMPLE gets as far as its secrets.
    def kept_store
        held = ENV.fetch("SESAM_DATABASE_URL", nil)
        Dir.mktmpdir("sesam-example-kept") do |dir|
            ENV["SESAM_DATABASE_URL"] = "sqlite://#{dir}/users.db"
            yield
        end
    ensure
        ENV["SESAM_DATABASE_URL"] = held
    end
end

# examples/minimal: alice, added at boot with a password, signs in,
# reaches the route behind sesam.user!, and signs out.
class MinimalExampleTest < Minitest::Test
    include ExampleRun

    def setup
        super
        boot("minimal")
    end

    def test_alice_signs_in_and_reaches_the_route
        assert_equal 200, signed_in_as_alice, "alice's sign-in refused"
        assert_equal 200, call(:get, "/secret")
        assert_equal "alice", reply.dig("data", "user"),
                     "the route does not answer alice"
    end

    def test_the_route_refuses_a_caller_with_no_session
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret"),
                       "the route answered a caller with no session"
    end

    def test_signing_out_ends_the_session
        signed_in_as_alice
        call(:delete, "/session")
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret"),
                       "the route answered after signing out"
    end

    # Its secrets unset, an example does not start in production unless
    # SESAM_EXAMPLE asks for its fallback: that is in this tree for
    # anyone to read.
    def test_production_refuses_the_fallback_secrets
        held = ENV.fetch("RACK_ENV", nil)
        ENV["RACK_ENV"] = "production"
        ENV.delete("SESAM_EXAMPLE")
        error = assert_raises(RuntimeError) { kept_store { boot("minimal") } }
        assert_match(/ALICE_PASSWORD is not set/, error.message,
                     "a fallback secret served in production")
    ensure
        ENV["RACK_ENV"] = held
    end
end

# examples/rack, examples/minimal with no framework: alice signs in,
# reaches the application's route behind sesam's RackMiddleware, and
# signs out; a caller with no session, and a request naming another
# host, are refused before the application.
class RackExampleTest < Minitest::Test
    include ExampleRun

    def setup
        super
        boot("rack")
    end

    # The Endpoint the example's RackMiddleware made, reached through
    # what stands in front of it (its host check: Rack::Protection's
    # #app is the application it wraps).
    def endpoint
        found = app
        found = found.app until found.is_a?(Sesam::Web::RackMiddleware)
        found.endpoint
    end

    def test_alice_signs_in_and_reaches_the_route
        assert_equal 200, signed_in_as_alice, "alice's sign-in refused"
        assert_equal 200, call(:get, "/secret")
        assert_equal "alice", reply.dig("data", "user"),
                     "the route does not answer alice"
    end

    def test_the_route_refuses_a_caller_with_no_session
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret"),
                       "the route answered a caller with no session"
    end

    def test_signing_out_ends_the_session
        signed_in_as_alice
        call(:delete, "/session")
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret"),
                       "the route answered after signing out"
    end

    def test_another_host_is_refused
        assert_equal 403, call(:post, "/session/password",
                               { name: "alice", password: },
                               host: "evil.example"),
                     "a sign-in naming another host served"
        assert_empty rack_mock_session.cookie_jar.to_hash,
                     "a session given to a request naming another host"
    end

    # A HEAD of the application's route, served and not found, is
    # answered with no body: Rack::Lint passes it.
    def test_a_head_is_answered_with_no_body
        signed_in_as_alice
        held = last_response["set-cookie"][/[^;]*/]
        linted = Rack::MockRequest.new(Rack::Lint.new(app))
        answers = %w[/secret /nowhere].map do |path|
            got = linted.request("HEAD", "https://#{HOST}#{path}",
                                 "HTTP_HOST" => HOST,
                                 "HTTP_COOKIE" => held)
            [got.status, got.body]
        end
        assert_equal [[200, ""], [404, ""]], answers
    end
end

# examples/roda: examples/minimal on Roda, its routing tree gated by
# sesam's plugin and its host checked outside it, the class served
# frozen.
class RodaExampleTest < Minitest::Test
    include ExampleRun

    OTHER = "elsewhere.example.net"

    def setup
        super
        boot("roda")
    end

    def test_alice_signs_in_and_reaches_the_route
        assert_equal 200, signed_in_as_alice, "alice's sign-in refused"
        assert_equal 200, call(:get, "/secret")
        assert_equal "alice", reply.dig("data", "user"),
                     "the route does not answer alice"
    end

    def test_the_route_refuses_a_caller_with_no_session
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret"),
                       "the route answered a caller with no session"
    end

    def test_signing_out_ends_the_session
        signed_in_as_alice
        call(:delete, "/session")
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret"),
                       "the route answered after signing out"
    end

    def test_another_host_is_refused_before_sesam
        assert_equal 403, call(:get, "/session", host: OTHER),
                     "a host not named served"
        assert_equal "Host not permitted", last_response.body
        assert_equal 403, call(:get, "/session",
                               "HTTP_X_FORWARDED_HOST" => OTHER),
                     "a forwarded host not named served"
    end

    def test_the_class_served_is_frozen
        assert_predicate roda, :frozen?
        assert_operator roda, :<, RodaExampleApp
    end
end

# examples/passkeys: a passkey signs alice in without her name, and a
# security key of hers is asked after her password.
class PasskeysExampleTest < Minitest::Test
    include ExampleRun

    def setup
        super
        boot("passkeys")
        @client = WebAuthn::FakeClient.new(endpoint.settings.passkey.origin)
        signed_in_as_alice
    end

    def test_a_passkey_signs_in_without_a_name
        assert_equal 201, register(discoverable: true)
        clear_cookies
        assert_equal 200, call(:post, "/session/challenge"),
                     "no passkey sign-in offered"
        got = @client.get(challenge: reply.dig("data", "challenge"),
                          user_verified: true, user_handle: handle)
        assert_equal 200, call(:post, "/session", { credential: got }),
                     "the passkey did not sign alice in"
        assert_equal %w[alice passkey], who_and_how
    end

    def test_a_security_key_is_asked_after_the_password
        assert_equal 201, register(discoverable: false)
        clear_cookies
        assert_equal 202, signed_in_as_alice, "no second proof asked"
        pending = reply.dig("data", "pending")
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret"),
                       "the password alone reached the route"
        assert_equal 200, second(pending),
                     "the security key did not complete the sign-in"
        assert_equal ["alice", "password+passkey"], who_and_how
    end

    private

    # A passkey of alice's registered, her password confirming it.
    def register(discoverable:)
        call(:post, "/passkeys/challenge", { current: password, discoverable: })
        made = @client.create(challenge: reply.dig("data", "challenge"),
                              user_verified: true)
        call(:post, "/passkeys", { credential: made, label: "phone" })
    end

    # The sign-in `pending` completed by the security key.
    def second(pending)
        call(:post, "/session/second/challenge", { pending: })
        got = @client.get(challenge: reply.dig("data", "challenge"))
        call(:post, "/session/second", { pending:, credential: got })
    end

    # The handle the example's Passkey gives alice, as her authenticator
    # returns it.
    def handle = OpenSSL::Digest.digest("SHA256", "example/alice")

    def who_and_how
        call(:get, "/secret")
        user = reply.dig("data", "user")
        call(:get, "/session")
        [user, reply.dig("data", "how")]
    end
end

# examples/totp: alice sets up an authenticator app, her password
# confirming it, and her sign-in then asks a code of it.
class TotpExampleTest < Minitest::Test
    include ExampleRun

    def setup
        super
        boot("totp")
        signed_in_as_alice
    end

    def test_an_app_is_enrolled_by_its_first_code
        assert_equal 201, enrolled.first, "the app's first code refused"
        call(:get, "/totp")
        assert reply.dig("data", "enrolled"), "no app set up"
    end

    def test_a_sign_in_asks_a_code_of_the_app
        _, secret = enrolled
        clear_cookies
        pending = asked_a_code
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret"),
                       "the password alone reached the route"
        assert_equal 200, call(:post, "/session/second",
                               { pending:, totp: code(secret, 1) }),
                     "the app's code did not complete the sign-in"
        assert_equal 200, call(:get, "/secret")
    end

    private

    # The status of alice's app set up, and its secret: asked, her
    # password confirming it, and kept by its first code.
    def enrolled
        call(:post, "/totp/secret", { current: password })
        secret, pending = reply["data"].values_at("secret", "pending")
        [call(:post, "/totp", { pending:, totp: code(secret) }), secret]
    end

    # alice's password given, a code of her app asked: the pending token.
    def asked_a_code
        assert_equal 202, signed_in_as_alice, "no code asked"
        assert_equal %w[totp], reply.dig("data", "second"), "no code asked"
        reply.dig("data", "pending")
    end

    # The app's code `ahead` steps from now.
    def code(secret, ahead = 0)
        totp = endpoint.settings.totp
        totp.code(secret, totp.step + ahead)
    end
end

# examples/recovery, at the host of its base URL (APP_URL, its
# example-only fallback here), the one it permits: a link asked by
# alice's address is mailed (printed) to her, at that host whatever
# Host the ask named, and spent on a new password, which then signs
# her in.
class RecoveryExampleTest < Minitest::Test
    include ExampleRun

    NEW = "a new long password"
    SITE = "app.example.org"

    def setup
        super
        boot("recovery")
    end

    def test_a_link_asked_by_address_sets_a_new_password
        token = mailed_to("alice@example.org")
        at(:post, "/session/invite/check", { token: })
        assert_equal "alice", reply.dig("data", "name"), "not alice's link"
        assert_equal 200, at(:post, "/session/invite",
                             { token:, password: NEW }),
                     "the link not spent on a new password"
        assert_equal 200, at(:post, "/session/password",
                             { name: "alice", password: NEW }),
                     "the new password does not sign alice in"
    end

    def test_a_link_asked_for_nobody_is_answered_alike
        assert_equal 202, ask("carol@example.org")
        assert_nil mailed, "a link mailed for nobody"
    end

    # The link is built from the base URL, never from the request: an
    # instance letting every host through (no hosts named) still mails
    # its own host to an ask naming another.
    def test_recovery_mails_a_link_to_its_own_host_whatever_host_says
        served.set :host_authorization, { permitted_hosts: [] }
        @app = served.new
        assert_equal 202, ask("alice@example.org", host: "evil.example")
        assert_match(%r{mail to alice@example.org: https://#{SITE}/welcome#},
                     @said.string, "the link points at the host asked")
    end

    # The page the link opens answers a caller not signed in: it is
    # mounted outside the gate.
    def test_the_link_s_page_is_open
        assert_equal 200, at(:get, "/welcome"), "the link's page gated"
        assert_includes last_response.body, "/session/invite"
    end

    def test_another_host_is_refused
        assert_equal 403, ask("alice@example.org", host: "evil.example"),
                     "an ask naming another host served"
        assert_nil mailed, "a link mailed to an ask naming another host"
    end

    private

    # A call to the host the example permits unless told (`host:`).
    def at(verb, path, body = nil, **told)
        call(verb, path, body, host: SITE, **told)
    end

    def ask(who, **told) = at(:post, "/session/recover", { who: }, **told)

    # The token of the link mailed for `who`, asked.
    def mailed_to(who)
        assert_equal 202, ask(who)
        mailed.tap { refute_nil it, "no link mailed to #{who}" }
    end

    # The token of the link the example printed as its mail, if any.
    def mailed = @said.string[%r{https?://\S+#(\S+)}, 1]
end

# examples/lan-and-keys, behind its proxy on loopback: a LAN caller is
# admitted as the LAN but is no user, a key printed at boot is alice's,
# and a caller off the LAN with neither is refused.
class LanAndKeysExampleTest < Minitest::Test
    include ExampleRun

    LAN = "192.0.2.7"
    WAN = "203.0.113.7"

    def setup
        super
        boot("lan-and-keys")
    end

    def test_a_lan_caller_is_admitted_as_the_lan
        assert_equal 200, by(LAN, :get, "/status"), "the LAN refused"
        assert_equal "lan:#{LAN}", reply.dig("data", "who")
    end

    def test_the_lan_is_no_user
        assert_equal 403, by(LAN, :get, "/me"), "the LAN taken for a user"
        assert_equal "user_required", reply["code"]
    end

    def test_a_key_printed_at_boot_is_alice_s
        key = @said.string[/key for alice: (\S+)/, 1]
        assert_equal 200, by(WAN, :get, "/me",
                             "HTTP_AUTHORIZATION" => "Bearer #{key}"),
                     "alice's key refused"
        assert_equal "alice", reply.dig("data", "user")
    end

    def test_a_caller_off_the_lan_is_refused
        assert_refusal 401, "sign_in_required",
                       by(WAN, :get, "/status"),
                       "a caller off the LAN with no key admitted"
    end

    private

    # A call `peer` makes through the proxy, which says so in Forwarded,
    # to the host the example permits.
    def by(peer, verb, path, host: "app.example.org", **headers)
        proxied = { "REMOTE_ADDR" => "127.0.0.1",
                    "HTTP_FORWARDED" => "for=#{peer}" }
        call(verb, path, host:, **headers, **proxied)
    end
end

# examples/email-change: alice asks for a new address, her password
# confirming it; the link mailed to it sets it, and the old one is told.
# On a Sequel store whatever the suite runs on: the example keeps its
# addresses in a table of the database.
class EmailChangeExampleTest < Minitest::Test
    include ExampleRun

    NEW = "alice@new.example.org"

    def setup
        super
        boot("email-change")
        signed_in_as_alice
    end

    def test_a_link_mailed_to_the_new_address_sets_it
        assert_equal 202, call(:put, "/me/email",
                               { current: password, email: NEW }),
                     "the change not asked"
        token = @said.string[/mail to #{NEW}: \S+#(\S+)/o, 1]
        assert_equal 200, call(:post, "/email/confirm", { token: }),
                     "the link did not set the address"
        assert_equal NEW, reply.dig("data", "email")
        assert_match(/mail to alice@example.org: your address changed/,
                     @said.string, "the old address not told")
    end

    # A user invited holds no row in the application's table: the first
    # address they ask for makes it, and there is no old one to tell.
    def test_an_invited_user_sets_an_address_to_the_end
        invited("bob")
        assert_equal 202, ask("bob@new.example.org")
        token = @said.string[/mail to bob@new.example.org: \S+#(\S+)/, 1]
        assert_equal 200, call(:post, "/email/confirm", { token: }),
                     "the link did not set an invited user's address"
        assert_equal "bob@new.example.org", reply.dig("data", "email")
        assert_equal 1, @said.string.scan("mail to").size, "a notice mailed"
    end

    def test_a_change_unconfirmed_is_refused
        assert_equal 403, call(:put, "/me/email", { email: NEW }),
                     "a change asked without the password"
        assert_equal "confirmation_required", reply["code"]
        refute_match(/mail to #{NEW}/o, @said.string, "a link mailed")
    end

    # An address carrying a line break would write a header of the mail
    # it is sent in: refused before the password is asked.
    def test_an_address_with_a_line_break_is_refused
        crlf = "#{NEW}\r\nBcc: carol@example.org"
        assert_refusal 422, "change_refused",
                       call(:put, "/me/email", { email: crlf }),
                       "an address with CRLF taken"
        assert_equal "email", reply["field"], "the field refused not named"
        refute_match(/mail to/, @said.string, "a link mailed")
    end

    def test_an_address_that_is_none_is_refused
        assert_refusal 422, "change_refused",
                       call(:put, "/me/email",
                            { current: password, email: "alice" }),
                       "an address that is none taken"
    end

    # Each ask mails a link to an address the asker names: counted by
    # caller, 429 past a few a window.
    def test_asks_past_the_limit_are_refused
        3.times do |n|
            assert_equal 202, ask("alice#{n}@new.example.org"),
                         "ask #{n + 1} of the window refused"
        end
        assert_equal 429, ask(NEW), "a fourth ask in the window served"
        assert_equal "too_many_tries", reply["code"]
    end

    private

    def ask(email) = call(:put, "/me/email", { current: password, email: })

    # `name` added and invited, their password set by the invitation,
    # signed in.
    def invited(name)
        clear_cookies
        token = endpoint.settings.with_users do |users|
            users.add(name)
            users.invite(name)
        end
        call(:post, "/session/invite", { token:, password: })
        call(:post, "/session/password", { name:, password: })
    end
end

# examples/email-change deployed at an APP_URL of its own: the link it
# mails is at that address.
class EmailChangeUrlTest < Minitest::Test
    include ExampleRun

    SITE = "mail.example.net"

    def setup
        super
        @url = ENV.fetch("APP_URL", nil)
        ENV["APP_URL"] = "https://#{SITE}"
        # Its middleware built afresh, for the host permitted: Sinatra
        # builds its own once a process.
        @app = boot("email-change").new
    end

    def teardown
        super
        ENV["APP_URL"] = @url
    end

    def test_the_link_is_at_app_url
        call(:post, "/session/password", { name: "alice", password: },
             host: SITE)
        call(:put, "/me/email",
             { current: password, email: "alice@new.example.org" }, host: SITE)
        assert_match(%r{mail to alice@new.example.org: https://#{SITE}/email#},
                     @said.string, "the link not at APP_URL")
    end
end

# examples/lan-and-keys in production, where Sinatra permits every
# host unless told: the host the example names is served, and a
# request naming another, in Host or in a forwarded header, is refused
# (403) before sesam reads a profile or counts a failure, from the LAN
# too, where alice is known at an address (LAN): a profile is a user's.
class LanAndKeysProductionTest < Minitest::Test
    include ExampleRun

    LAN = "192.0.2.7"
    WAN = "203.0.113.7"
    OTHER = "elsewhere.example.net"
    GIVEN = { "RACK_ENV" => "production", "SESSION_SECRET" => "p" * 40,
              "ALICE_PASSWORD" => "a production password" }.freeze

    # A table of profiles writing down each name it is read for.
    Profiles = Struct.new(:read) do
        def fetch(name, default) = read.push(name) && default
    end

    def setup
        super
        @held = GIVEN.keys.to_h { [it, ENV.fetch(it, nil)] }
        ENV.update(GIVEN)
        @class = boot("lan-and-keys")
        # Its middleware built afresh in production (@app): Sinatra
        # builds its own once a process, at the first request.
        @was = @class.environment
        @class.set :environment, :production
        profiled(@profiles = Profiles.new([]))
        endpoint.settings.with_users { it.address!("alice", LAN) }
        @app = @class.new
    end

    def teardown
        super
        @class.set :environment, @was
        ENV.update(@held)
    end

    def test_the_host_named_is_served
        assert_equal 200, by(LAN, :get, "/session"), "the host named refused"
        assert_equal %w[alice], @profiles.read, "no profile read for the LAN"
        assert_equal 200, by(WAN, :post, "/session/password",
                             { name: "alice", password: })
    end

    def test_another_host_is_refused_before_a_profile_is_read
        assert_equal 403, by(LAN, :get, "/session", host: OTHER),
                     "another host served to the LAN"
        assert_equal "Host not permitted", last_response.body,
                     "not refused for its host"
        assert_empty @profiles.read, "a profile read for another host"
    end

    def test_another_forwarded_host_is_refused_alike
        assert_equal 403, by(LAN, :get, "/session",
                             "HTTP_X_FORWARDED_HOST" => OTHER),
                     "another host in X-Forwarded-Host served to the LAN"
        assert_equal 403, by(LAN, :get, "/session",
                             "HTTP_FORWARDED" => "for=#{LAN};host=#{OTHER}"),
                     "another host in Forwarded served to the LAN"
        assert_empty @profiles.read, "a profile read for another host"
    end

    def test_another_host_counts_no_failure
        6.times do
            assert_equal 403, by(WAN, :post, "/session/password",
                                 { name: "alice", password: "wrong" },
                                 host: OTHER)
        end
        assert_nil last_response.headers["Set-Cookie"]
        assert_equal 200, by(WAN, :post, "/session/password",
                             { name: "alice", password: }),
                     "failures counted for another host"
    end

    private

    # The application bound again as config.ru binds it, its hooks
    # given `profiles`.
    def profiled(profiles)
        Sesam::Web::SinatraExtension.bind(
            @class, settings: endpoint.settings,
                    hooks: LanAndKeysHooks.new(profiles)
        )
    end

    # A call `peer` makes through the proxy (Forwarded), to the host
    # the example names unless told (`host:`).
    def by(peer, verb, path, body = nil, **told)
        given = { host: "app.example.org", "REMOTE_ADDR" => "127.0.0.1",
                  "HTTP_FORWARDED" => "for=#{peer}" }
        call(verb, path, body, **given, **told)
    end
end

# examples/recovery in production: the link mailed is at the host of
# APP_URL, the one host the example permits, and an ask naming another
# is refused (403) with nothing mailed; APP_URL unset, the example
# does not start, its fallback being no deployment's host.
class RecoveryProductionTest < Minitest::Test
    include ExampleRun

    SITE = "sign-in.example.net"
    GIVEN = { "RACK_ENV" => "production", "SESSION_SECRET" => "p" * 40,
              "ALICE_PASSWORD" => "a production password",
              "APP_URL" => "https://#{SITE}" }.freeze

    def setup
        super
        @held = GIVEN.keys.to_h { [it, ENV.fetch(it, nil)] }
        ENV.update(GIVEN)
    end

    def teardown
        super
        @class&.set :environment, @was
        ENV.update(@held)
    end

    def test_the_link_is_at_the_host_of_app_url
        booted
        assert_equal 202, ask(SITE), "the host of APP_URL refused"
        assert_match(%r{mail to alice@example.org: https://#{SITE}/welcome#},
                     @said.string, "the link not at the host of APP_URL")
    end

    def test_an_ask_naming_another_host_is_refused
        booted
        assert_equal 403, ask("evil.example"), "another host served"
        assert_equal "Host not permitted", last_response.body,
                     "not refused for its host"
        refute_match(/mail to/, @said.string, "a link mailed")
    end

    def test_production_refuses_the_fallback_url
        ENV["APP_URL"] = nil
        ENV.delete("SESAM_EXAMPLE")
        error = assert_raises(RuntimeError) { kept_store { boot("recovery") } }
        assert_match(/APP_URL is not set/, error.message,
                     "the fallback host served in production")
    end

    private

    # The example booted, its middleware built afresh in production
    # (@app): Sinatra builds its own once a process.
    def booted
        boot("recovery")
        @class = served
        @was = @class.environment
        @class.set :environment, :production
        @app = @class.new
    end

    def ask(host)
        call(:post, "/session/recover", { who: "alice@example.org" }, host:)
    end
end

# Every example, SESAM_EXAMPLE unset and its settings not given,
# refuses to boot, naming what to set, whatever the environment says it
# is: a fallback is in this tree for anyone to read, and a deployment
# names itself production, staging or anything else.
class ExampleFallbacksOptInTest < Minitest::Test
    include ExampleRun

    NAMES = %w[minimal passkeys totp recovery lan-and-keys email-change
               roda].freeze
    SETTINGS = %w[ALICE_PASSWORD SESSION_SECRET TOTP_SECRET APP_URL
                  PASSKEY_ORIGIN PROXIES SESAM_DATABASE_URL
                  SESAM_STORE_PATH].freeze
    MODES = [{}, { "RACK_ENV" => "staging" }, { "RACK_ENV" => "Production" },
             { "APP_ENV" => "production" }].freeze

    def setup
        super
        named = SETTINGS + %w[SESAM_EXAMPLE RACK_ENV APP_ENV]
        @held = named.to_h { [it, ENV.fetch(it, nil)] }
        named.each { ENV.delete(it) }
    end

    def teardown
        ENV.update(@held)
        super
    end

    def test_no_example_boots_on_its_fallbacks_unasked
        NAMES.product(MODES).each do |name, mode|
            ENV.update(mode)
            error = assert_raises(RuntimeError, "#{name} booted in #{mode}") do
                kept_store { boot(name) }
            end
            assert_match(/ is not set: set it, or SESAM_EXAMPLE=1/,
                         error.message,
                         "#{name} in #{mode}: the refusal names no opt-in")
            mode.each_key { ENV.delete(it) }
        end
    end

    # So are the proxies, every other given: a deployment behind one it
    # did not name would count all its clients as one. examples/lan-and-keys
    # writes its own.
    def test_no_example_boots_on_no_proxies_unasked
        ENV.update(ExampleStoreKeptTest::GIVEN.except("PROXIES"))
        (NAMES - %w[lan-and-keys] + %w[rack]).each do |name|
            error = assert_raises(RuntimeError, "#{name} booted") do
                kept_store { boot(name) }
            end
            assert_match(/PROXIES is not set/, error.message, name)
        end
    end

    # The origin passkeys are bound to is a setting as the secrets are:
    # every other given, passkeys refuses to boot without it.
    def test_passkeys_boots_on_no_origin_unasked
        ENV.update(ExampleStoreKeptTest::GIVEN.except("PASSKEY_ORIGIN"))
        error = assert_raises(RuntimeError, "passkeys booted") do
            kept_store { boot("passkeys") }
        end
        assert_match(/PASSKEY_ORIGIN is not set/, error.message,
                     "passkeys started on a fallback origin")
    end

    # Nothing booted, nothing to drain.
    def app = nil
end

# Every example on a JsonStore kept across two boots: the second adds
# nobody, so that alice's own password (set through an invitation in a
# deployment) and her keys survive a restart, and no key is minted.
class ExampleKeptStoreTest < Minitest::Test
    include ExampleRun

    NAMES = %w[minimal passkeys totp recovery lan-and-keys roda].freeze
    OWN = "alice's own password"

    def setup
        super
        @dir = Dir.mktmpdir("sesam-example-kept")
    end

    def teardown
        super
        FileUtils.remove_entry(@dir)
    end

    def test_a_second_boot_keeps_alice_as_she_is
        NAMES.each do |name|
            keys, again = restarted(name)
            assert again.password_match?("alice", OWN),
                   "#{name}: a second boot changed alice's password"
            assert_equal keys, again.keys_of("alice").size,
                         "#{name}: a second boot minted a key"
        end
    end

    def test_a_key_is_printed_only_when_minted
        path = File.join(@dir, "keys.json")
        kept("lan-and-keys", path)
        @said.truncate(0)
        kept("lan-and-keys", path)
        refute_match(/key for alice/, @said.string,
                     "a second boot printed a key")
    end

    private

    # `name` booted twice on one JsonStore, alice given her own password
    # between: how many keys she had before the second boot, and the
    # users after it.
    def restarted(name)
        path = File.join(@dir, "#{name}.json")
        users = kept(name, path)
        users.password!("alice", OWN)
        [users.keys_of("alice").size, kept(name, path)]
    end

    # `name` booted on the JsonStore at `path`; its users there.
    def kept(name, path)
        SesamExample.stub(:store, -> { Sesam::JsonStore.new(path) }) do
            boot(name)
        end
        drain
        Sesam::Users.new(Sesam::JsonStore.new(path))
    end
end

# The store is the application's to keep: SESAM_EXAMPLE unset, an
# example given its secrets but neither SESAM_DATABASE_URL nor
# SESAM_STORE_PATH refuses to boot, naming them, where an empty store
# at each boot would forget every password and key set since; given
# one, it keeps its users there, across boots.
class ExampleStoreKeptTest < Minitest::Test
    include ExampleRun

    STORES = %w[SESAM_DATABASE_URL SESAM_STORE_PATH].freeze
    GIVEN = { "ALICE_PASSWORD" => "a deployment's password",
              "SESSION_SECRET" => "s" * 40, "TOTP_SECRET" => "t" * 40,
              "APP_URL" => "https://app.example.org",
              "PASSKEY_ORIGIN" => "https://app.example.org",
              "PROXIES" => "127.0.0.1, 192.0.2.0/28" }.freeze

    def setup
        super
        named = GIVEN.keys + STORES + %w[SESAM_EXAMPLE]
        @held = named.to_h { [it, ENV.fetch(it, nil)] }
        (STORES + %w[SESAM_EXAMPLE]).each { ENV.delete(it) }
        ENV.update(GIVEN)
        @dir = Dir.mktmpdir("sesam-example-store")
    end

    def teardown
        super
        ENV.update(@held)
        FileUtils.remove_entry(@dir)
    end

    def test_no_example_boots_on_a_store_it_does_not_keep
        ExampleFallbacksOptInTest::NAMES.each do |name|
            error = assert_raises(RuntimeError, "#{name} booted unkept") do
                boot(name)
            end
            assert_match(/SESAM_DATABASE_URL/, error.message,
                         "#{name}: the refusal names no store to keep")
        end
    end

    def test_a_json_store_is_kept_at_its_path
        ENV["SESAM_STORE_PATH"] = File.join(@dir, "users.json")
        boot("minimal")
        path = ENV.fetch("SESAM_STORE_PATH")
        users = Sesam::Users.new(Sesam::JsonStore.new(path))
        assert users.exists?("alice"), "alice not kept at SESAM_STORE_PATH"
    end

    # PROXIES, addresses and networks, are the settings' proxies.
    def test_the_proxies_given_are_trusted
        boot_kept("minimal")
        trusted = %w[127.0.0.1 192.0.2.9 192.0.2.99].map do |address|
            endpoint.settings.proxy?(address)
        end
        assert_equal [true, true, false], trusted
    end

    # email-change, on its own table beside sesam's, booted twice: the
    # password alice set between the boots signs her in after.
    def test_a_database_is_kept_at_its_url
        ENV["SESAM_DATABASE_URL"] = "sqlite://#{File.join(@dir, "users.db")}"
        boot("email-change")
        @password = "alice's own password"
        Sequel.connect(ENV.fetch("SESAM_DATABASE_URL")) do |db|
            Sesam::Users.new(Sesam::SequelStore.new(db))
                        .password!("alice", password)
        end
        boot("email-change")
        assert_equal 200, signed_in_as_alice, "alice not kept in the database"
    end

    private

    def boot_kept(name) = kept_store { boot(name) }

    def password = @password || GIVEN["ALICE_PASSWORD"]
end

# Every example in production, where Sinatra permits every host unless
# told: the host of APP_URL reaches sesam (401, no caller), and a
# request naming another is refused (403) before any route runs.
class ExampleHostsTest < Minitest::Test
    include ExampleRun

    NAMES = %w[minimal passkeys totp email-change].freeze
    OTHER = "elsewhere.example.net"

    def test_each_example_refuses_a_host_it_does_not_name
        NAMES.each do |name|
            in_production(name) do
                assert_refusal 401, "sign_in_required",
                               call(:get, "/session"),
                               "#{name}: its own host not served"
                assert_equal 403, call(:get, "/session", host: OTHER),
                             "#{name}: a host not named served"
                assert_equal "Host not permitted", last_response.body
            end
        end
    end

    private

    # The block run on `name` booted, its middleware built afresh in
    # production (@app): Sinatra builds its own once a process.
    def in_production(name)
        booted = boot(name)
        was = booted.environment
        booted.set :environment, :production
        @app = booted.new
        yield
    ensure
        booted&.set :environment, was
    end
end

# README's samples that say an example runs them whole: each line of
# code in one is a line of that example, its comment aside, so that
# what README shows is what the example runs.
class ReadmeExamplesTest < Minitest::Test
    # README and the guides under docs/, one text.
    README = Dir[File.expand_path("../{README.md,docs/*.md}", __dir__)]
             .map { File.read(it) }.join("\n").freeze

    # A link to an example closing the paragraph before a ruby sample.
    LINKED = %r{\[examples/([\w-]+)\]\([^)]*\):\n\n```ruby\n(.*?)^```}m

    def test_the_samples_linked_are_these
        assert_equal %w[email-change minimal],
                     README.scan(LINKED).map(&:first).sort,
                     "a sample linked to an example not checked"
    end

    def test_every_line_of_a_linked_sample_is_its_example_s
        README.scan(LINKED).each do |name, sample|
            assert_empty code(sample) - example(name),
                         "README's sample is not examples/#{name}'s"
        end
    end

    # README's administrator routes (sign in as someone, a one-shot link
    # for someone): each gives a way into another's account, so its
    # guard asks the administrator's own proof, given just now
    # (sesam.fresh!), not any session or key of theirs; the name the
    # caller wrote goes into the audit line quoted, so that no line
    # break in it writes a line of its own.
    ADMIN = README.split("```ruby\n")
                  .select { it.start_with?("post(\"/admin/") }
                  .map { it.split("```").first }.freeze

    def test_the_administrator_samples_ask_a_fresh_proof
        assert_equal 2, ADMIN.size, "an administrator sample not found"
        ADMIN.each do |sample|
            assert_match(/halt 403 unless admin\?\(sesam\.fresh!\)/, sample,
                         "an administrator sample guarded by any session")
        end
    end

    def test_the_audit_line_quotes_the_name
        audits = ADMIN.flat_map { it.scan(/^\s*audit\(.*$/) }
        refute_empty audits, "no audit line in the administrator samples"
        audits.each do |line|
            assert_match(/params\["name"\]\.inspect/, line,
                         "the audit line writes the name unquoted")
        end
    end

    private

    # Its lines of code, stripped, comments and blank lines left out.
    def code(text)
        text.lines.map { it.sub(/(\A|\s)# .*/, "").strip }.reject(&:empty?)
    end

    def example(name)
        Dir[File.join(ExampleRun::ROOT, name, "*.{rb,ru}")]
            .flat_map { code(File.read(it)) }
    end
end

# The first user an example adds, on a store kept: whole or not at
# all, so that a boot refused (no ALICE_PASSWORD, one too short) leaves
# no alice nobody can sign in as, and the next adds her; and once,
# whatever process adds her meanwhile.
class ExampleFirstUserTest < Minitest::Test
    include ExampleRun

    # Every example's settings given, alice's password apart.
    GIVEN = { "SESSION_SECRET" => "s" * 40, "TOTP_SECRET" => "t" * 40,
              "APP_URL" => "https://#{HOST}", "PROXIES" => "",
              "PASSKEY_ORIGIN" => "https://#{HOST}" }.freeze
    NAMES = Dir.children(ROOT).select { File.exist?("#{ROOT}/#{it}/config.ru") }
    RIGHT = "a deployment's password"

    # The boots refused, by the password given: none, one too short.
    REFUSED = { nil => /ALICE_PASSWORD is not set/,
                "short" => /12 characters at least/ }.freeze

    def setup
        super
        @dir = Dir.mktmpdir("sesam-example-first")
        @held = ENV.to_h
        ENV.update(GIVEN)
        ENV.delete("SESAM_EXAMPLE")
    end

    # No example is left booted (ExampleRun drains one).
    def teardown
        @app = nil
        ENV.replace(@held)
        super
        FileUtils.remove_entry(@dir)
    end

    NAMES.each do |name|
        define_method(:"test_a_boot_refused_adds_no_alice_#{name}") do
            store = kept(name)
            REFUSED.each do |password, said|
                error = assert_raises(StandardError) { booted(name, password) }
                assert_match said, error.message
                assert_empty Sesam::Users.new(store).names, password.inspect
            end
            booted(name, RIGHT)
            assert_equal 200, signed_in, "alice cannot sign in"
        end
    end

    # Where the key is refused, alice is not kept without one, and no
    # key is printed.
    def test_a_boot_whose_key_fails_adds_no_alice
        store = kept("lan-and-keys")
        made_with(:key, ->(*, **) { raise IOError, "cut" }) do
            assert_raises(IOError) { booted("lan-and-keys", RIGHT) }
        end
        refute_match(/key for alice/, @said.string)
        assert_empty Sesam::Users.new(store).names
    end

    # Another process adds her as this one reads her password.
    def test_one_added_as_the_boot_begins_is_kept_as_she_is
        users = Sesam::Users.new(kept("minimal"))
        reading = lambda do |name|
            added(users) if name == "ALICE_PASSWORD" && !users.named("alice")
            GIVEN.fetch(name, RIGHT)
        end
        SesamExample.stub(:secret, reading) { booted("minimal", RIGHT) }
        assert users.password_match?("alice", "her own password")
    end

    # On a database whose transactions see no write kept since they
    # began, she is met by the insert alone.
    def test_one_added_and_not_seen_is_kept_as_she_is
        users = Sesam::Users.new(kept("minimal"))
        added(users)
        made_with(:named, ->(*) {}) { booted("minimal", RIGHT) }
        assert users.password_match?("alice", "her own password")
    end

    private

    # The store kept (in @dir) the example `name` boots on: the suite's
    # kind, but Sequel's for an example keeping tables of its own.
    def kept(name)
        if TestStore::KIND == "json" && name != "email-change"
            ENV["SESAM_STORE_PATH"] = "#{@dir}/users.json"
        else
            ENV["SESAM_DATABASE_URL"] = "sqlite://#{@dir}/users.db"
        end
        SesamExample.store
    end

    def booted(name, password)
        ENV["ALICE_PASSWORD"] = password
        boot(name)
    end

    def added(users)
        users.add("alice")
        users.password!("alice", "her own password")
    end

    # The block run with each Users made there answering `method` by
    # `answer`.
    def made_with(method, answer, &)
        made = Sesam::Users.method(:new)
        answering = lambda do |*given, **more|
            made.call(*given, **more).tap do |users|
                users.define_singleton_method(method, &answer)
            end
        end
        Sesam::Users.stub(:new, answering, &)
    end

    def signed_in
        post("https://#{HOST}/session/password",
             JSON.generate({ name: "alice", password: RIGHT }),
             { "CONTENT_TYPE" => "application/json" })
        last_response.status
    end
end
