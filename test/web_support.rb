# frozen_string_literal: true

require "json"
require "minitest/mock"
require "openssl"
require "rack/test"

require "test_helper"
require "suite_policies"
require "sesam/passkey"
require "sesam/web/sinatra_extension"
# fake_client reaches for Forwardable without requiring it.
require "forwardable"
require "webauthn/fake_client"

# What the gate's and the routes' tests share: a store holding alice
# and bruno, each with their key (ALICE, BRUNO); addresses from the
# documentation ranges (RFC 5737) and names under example.org; and an
# application as small as sesam allows, whose hooks write down what they
# were told.
module WebSupport
    include Rack::Test::Methods
    include RefusalAssertion

    ALICE    = "alice-0123456789abcdef0123456789abcdef"
    BRUNO    = "bruno-fedcba9876543210fedcba9876543210"
    SECRET   = "s" * 40
    LAN      = "192.0.2.10"
    WAN      = "203.0.113.7"
    HOST     = "app.example.org"
    ORIGIN   = "https://#{HOST}".freeze
    PASSWORD = "a long enough password"

    def setup
        @store = TestStore.fresh
        { "alice" => ALICE, "bruno" => BRUNO }.each { keyed(*it) }
        @told = []
        @profiles = {}
    end

    def users = Sesam::Users.new(@store)

    # `name` added, with `key` as theirs: put in as Users#key keeps one
    # (its digest), since that makes up its own.
    def keyed(name, key)
        users.add(name)
        @store.insert(
            :user_keys,
            { user: name, digest: OpenSSL::Digest.hexdigest("SHA256", key),
              label: nil, created_at: Sesam::Stamp.ms(Time.now) }
        )
    end

    # The LAN this suite trusts: loopback and 192.0.2.0/24, behind no
    # proxy; keys, passwords and passkeys signing in unless a test
    # says; the invitations' policies SuitePolicies'.
    def settings(**given)
        given = { app: "app", lan: ["127.0.0.0/8", "192.0.2.0/24"],
                  proxies: [], session:, fresh_for: 600,
                  api_keys: true,
                  sign_in: %w[password passkey],
                  passkey: Sesam::Passkey.new(ORIGIN), **given }
        Sesam::Settings.new(store: ->(&block) { block.call(@store) },
                            **SuitePolicies.laid(given))
    end

    def session = Sesam::Session.new(SECRET, lifetime: 3600)

    def access(**) = settings(**).access

    # A request from `peer`, as Rack hands it over.
    def from(peer, **headers)
        { "REMOTE_ADDR" => peer, "HTTP_HOST" => HOST }.merge(headers)
    end

    # A cookie for `name`'s session, given by password under their
    # generations (Users#gens): a name no user holds is given some. Kept
    # in the store too, where the test has them kept (own_sessions).
    def cookie_env(name, now: Time.now)
        id = kept_session(name, now) if @given.to_h[:own_sessions]
        value = session.cookie_for(name, "/", how: "password", id:,
                                              gens: gens_of(name), now:)[:value]
        { "HTTP_COOKIE" => "__Host-sesam_session=#{value}" }
    end

    def kept_session(name, now)
        id = Sesam::Store.random_id
        identity = Sesam::Identity.new(name:, gens: gens_of(name),
                                       how: "password", at: now)
        users.session_kept(identity, id:, expires: now + 3600)
        id
    end

    def gens_of(name)
        users.gens(name) ||
            Sesam::Users::Gens.new(sessions: "s" * 16, given: "g" * 16,
                                   ways: "w" * 16)
    end

    # Built once a test, with the settings it gave (@given), and bound
    # (WebSupport.bind).
    def app
        @app ||= WebSupport.bind(
            TestApp.build(settings(**@given.to_h), @told, @profiles)
        )
    end

    # The test's hooks, a class (TestApp.hooks): a test defines a hook
    # of its own on it, the application bound again with a new one
    # before each call.
    def hooks = app.test_hooks

    # `klass` (TestApp.build's) bound with what it was built with: its
    # Settings, a new instance of its hooks class, and its renderer.
    def self.bind(klass)
        Sesam::Web::SinatraExtension.bind(
            klass, settings: klass.test_settings, hooks: klass.test_hooks.new,
                   replies: klass.test_replies.new
        )
    end

    # A call as a browser makes it, over https, from off the LAN unless
    # said, the application bound again first (a test changes it: a
    # hook defined, a route added); the status, once what it delivered
    # to the outbox ran.
    def call(verb, path, body = nil, peer: WAN, **headers)
        WebSupport.bind(app)
        send(verb, "https://#{HOST}#{path}", body && JSON.generate(body),
             from(peer, "CONTENT_TYPE" => "application/json", **headers))
        app.test_settings.outbox.drain
        last_response.status
    end

    def reply = JSON.parse(last_response.body)

    # The cookie of a ceremony of `kind`, as the last answer set it:
    # NAME=TOKEN.
    def begun_cookie(kind)
        last_response["set-cookie"][/__Host-sesam_ceremony_#{kind}=[^;]+/]
    end

    # The clock a second on, as a session issued now and one after would
    # be told apart.
    def travel(seconds, &)
        later = Time.now + seconds
        Time.stub(:now, later, &)
    end

    # `client`'s answer to the registration options just answered, its
    # user verified (a passkey registers only so).
    def created(client)
        client.create(challenge: reply.dig("data", "challenge"),
                      user_verified: true)
    end

    def signed_in_as_alice
        users.password!("alice", PASSWORD)
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
    end

    # The application: sesam's routes, routes behind the gate (GET
    # /secret, answering who; POST /as/NAME, its caller signing in as
    # NAME, and POST /link/NAME, a one-shot link for NAME, as an
    # administrator's routes would), and what it is bound with
    # (WebSupport.bind): the Settings, the hooks, the renderer.
    module TestApp
        def self.build(sesam, told, profiles)
            plain(sesam, told, profiles) do
                TestApp.routes(self)
                TestApp.token_routes(self)
                TestApp.proof_routes(self)
            end
        end

        # An application registering sesam, with the suite's settings
        # (TestApp.settings) and what WebSupport.bind binds it with,
        # nothing else: its routes and filters the block's, run on the
        # class, each request gated in front of them as sesam gates
        # every bound application.
        def self.plain(sesam, told, profiles, &)
            Class.new(Sinatra::Base) do
                register Sesam::Web::SinatraExtension
                set :test_settings, sesam
                set :test_hooks, TestApp.hooks(sesam, told, profiles)
                set :test_replies, Sesam::Web::Replies
                TestApp.settings(self)
                class_eval(&) if block_given?
            end
        end

        # An application's own use of tokens: one minted for "email"
        # carrying ?data=, spent by POST /email/confirm.
        def self.token_routes(app)
            app.post("/email/ask/:name") do
                api = sesam
                api.answer({ token: api.token("email", params["name"],
                                              data: params["data"].to_s) })
            end
            app.post("/email/confirm") do
                api = sesam
                api.answer(api.spend!("email", api.body["token"]).to_h)
            end
        end

        # Routes asking for a proof of the last minute (POST /proof),
        # and confirming their caller (POST /confirm, the body's
        # current).
        def self.proof_routes(app)
            app.post("/proof") do
                sesam.answer({ name: sesam.fresh!(within: 60) })
            end
            app.post("/confirm") do
                sesam.answer({ name: sesam.confirm!(sesam.body, within: 60) })
            end
        end

        def self.routes(app)
            app.get("/secret") { sesam.answer({ who: sesam.who }) }
            admin_routes(app)
        end

        # An administrator's: signing in as NAME, a one-shot link for it.
        def self.admin_routes(app)
            app.post("/as/:name") do
                api = sesam
                api.sign_in(params["name"], how: "as", by: api.who)
                api.answer({ name: params["name"] })
            end
            app.post("/link/:name") do
                sesam.answer({ token: sesam.link(params["name"]) })
            end
        end

        # Any host, errors raised. Sinatra's JSON CSRF guard refuses a
        # cross-site read of JSON by itself (a request with no Referer):
        # off here, so that what these tests see of a cross-site request
        # is sesam's gate.
        def self.settings(app)
            app.set :host_authorization, { permitted_hosts: [] }
            app.set :show_exceptions, false
            app.set :raise_errors, true
            app.set :protection, except: :json_csrf
        end

        # The hooks, a class of their own (TestHooks.build).
        def self.hooks(...) = TestHooks.build(...)
    end

    # The suite's hooks (TestApp.hooks).
    module TestHooks
        # The hooks, a class of their own below one holding the suite's
        # (Sesam::Web::Hooks's subclass): a test then defines its own on
        # the class over them, with no "method redefined" warning in the
        # gate's output. Those `sesam` leaves idle are not defined (the
        # Endpoint refuses them).
        def self.build(sesam, told, profiles)
            defaults = Class.new(Sesam::Web::Hooks)
            noting(defaults, told, profiles)
            recovery(defaults, told, profiles) if sesam.recovery
            coding(defaults, sesam)
            asked(defaults) if sesam.passwords_asked?
            Class.new(defaults)
        end

        # Who keeps the passwords, where sesam does not: nobody's is
        # right, unless a test says.
        def self.asked(defaults)
            defaults.define_method(:check_password) { |*| :wrong }
        end

        # What a change and a notice told, and the profiles.
        def self.noting(defaults, told, profiles)
            defaults.define_method(:changed) do |_ctx, change, store|
                told << [:changed, change.name, store.in_transaction?]
            end
            defaults.define_method(:notify) do |_ctx, name, kind, **|
                told << [:notify, name, kind]
            end
            defaults.define_method(:profile) do |_ctx, name|
                profiles.fetch(name, {})
            end
        end

        # Where a list names code, the hooks it needs (the Endpoint) as
        # the application's own, answering as sesam's defaults do: a
        # test sending codes defines its own over them.
        def self.coding(defaults, sesam)
            names = []
            names << :send_code if sesam.confirms.include?("code")
            names << :second_by if sesam.second.include?("code")
            names.each do |name|
                default = Sesam::Web::Hooks.instance_method(name)
                defaults.define_method(name) do |*given|
                    default.bind_call(self, *given)
                end
            end
        end

        # A user by their email (a profile's :email), and a link asked
        # for told, in its transaction.
        def self.recovery(defaults, told, profiles)
            defaults.define_method(:named) do |_ctx, text|
                profiles.find { |_, profile| profile[:email] == text }&.first
            end
            defaults.define_method(:recovery_asked) do |_ctx, name, store|
                told << [:asked, name, store.in_transaction?]
            end
            reaching(defaults, told, profiles)
        end

        # Reachable where a profile has an email, and a link mailed to
        # them told (true: handed).
        def self.reaching(defaults, told, profiles)
            defaults.define_method(:reachable?) do |_ctx, name|
                !profiles.dig(name, :email).nil?
            end
            defaults.define_method(:send_invitation) do |_ctx, name, token|
                told << [:invited, name, token]
                true
            end
        end
    end
end
