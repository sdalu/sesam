# frozen_string_literal: true

require "json"
require "rack/lint"
require "rack/mock_request"

require "test_helper"
require "suite_policies"
require "sesam/web/roda_plugin"

# What the tests of sesam's Roda front (RodaPlugin) share: alice with a
# password, and Roda applications configured with the suite's settings,
# each answering a tree whose every run is written down in @ran, called
# through Rack::MockRequest as a browser calls them.
module RodaSupport
    HOST     = "app.example.org"
    LAN      = "192.0.2.10"
    WAN      = "203.0.113.7"
    PASSWORD = "a long enough password"

    def setup
        @store = TestStore.fresh
        users = Sesam::Users.new(@store)
        users.add("alice")
        users.password!("alice", PASSWORD)
        @ran = []
    end

    # What GET /api answers: r.sesam's class, its caller, and whether
    # it is the one Api of the request.
    def self.api(routed)
        api = routed.sesam
        "#{api.class} #{api.who} #{api.equal?(routed.sesam)}"
    end

    # POST /as: its caller signs alice in, then redirects.
    def self.as(routed)
        routed.sesam.sign_in("alice", how: "as", by: routed.sesam.who)
        routed.redirect("/")
    end

    private

    # The application: sesam's plugin, then `more` run on the class,
    # then its tree (#tree).
    def app(&more)
        klass = Class.new(Roda)
        configured(klass)
        klass.class_exec(&more) if more
        tree(klass)
    end

    def configured(klass)
        klass.plugin Sesam::Web::RodaPlugin, settings: settings
        tree(klass)
    end

    # GET /secret answering its user, GET /api what r.sesam is, POST
    # /as signing its caller in as alice then redirecting, GET /broken
    # failing.
    def tree(klass)
        ran = @ran
        klass.route do |r|
            ran << :tree
            r.get("secret") { r.sesam.answer({ user: r.sesam.user! }) }
            r.get("api") { RodaSupport.api(r) }
            r.post("as") { RodaSupport.as(r) }
            r.get("broken") { raise IOError, "broken" }
        end
        klass
    end

    def settings
        given = { app: "app", lan: ["127.0.0.0/8", "192.0.2.0/24"],
                  proxies: [], fresh_for: 600, sign_in: %w[password],
                  session: Sesam::Session.new("s" * 40, lifetime: 3600) }
        Sesam::Settings.new(store: ->(&block) { block.call(@store) },
                            **SuitePolicies.laid(given))
    end

    # alice's session cookie, as `klass` answers her password.
    def signed_in(klass)
        got = call(klass, "POST", "/session/password",
                   { name: "alice", password: PASSWORD })
        assert_equal 200, got.status, "alice's sign-in refused"
        got.headers["set-cookie"][/\A__Host-sesam_session=[^;]*/]
    end

    # `klass`'s answer to `verb` `path` over https from `peer:` (off
    # the LAN unless given), as a browser sends it, through Rack::Lint.
    def call(klass, verb, path, body = nil, **given)
        peer = given.delete(:peer) { WAN }
        Rack::MockRequest.new(Rack::Lint.new(klass)).request(
            verb, "https://#{HOST}#{path}",
            input: body && JSON.generate(body),
            "CONTENT_TYPE" => "application/json", "REMOTE_ADDR" => peer,
            **given
        )
    end

    def data(got) = JSON.parse(got.body)["data"]

    # A refusal's status and code.
    def said(got) = [got.status, JSON.parse(got.body)["code"]]
end
