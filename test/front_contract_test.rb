# frozen_string_literal: true

require "front_contract"
require "rack/builder"
require "sesam/web/rack_middleware"
require "sesam/web/roda_plugin"
require "sesam/web/sinatra_extension"

# The contract (FrontContract) on Sinatra: the application registers
# sesam, gates its own routes in a before filter, and is bound last.
class SinatraContractTest < Minitest::Test
    include FrontContract

    # The application's class, its routes noting their path in
    # `reached`.
    def self.application(reached)
        Class.new(Sinatra::Base) do
            register Sesam::Web::SinatraExtension
            # sesam refuses a cross-site write itself (same_origin!).
            set :protection, except: :json_csrf
            set :host_authorization, { permitted_hosts: [] }
            set :show_exceptions, false
            set :raise_errors, true
            SinatraContractTest.gate(self, reached)
            SinatraContractTest.routes(self)
        end
    end

    # The gate as the application sets it, `reached` noted once it
    # admitted.
    def self.gate(app, reached)
        app.before do
            sesam.same_origin!
            sesam.admit! unless sesam.open?
            reached << request.path_info
        end
    end

    def self.routes(app)
        app.get("/secret") { sesam.answer({ user: sesam.user! }) }
        app.get("/plain") do
            content_type "text/plain"
            "plain"
        end
        app.post("/as") do
            headers "set-cookie" => "pref=1"
            sesam.sign_in("alice", how: "as", by: sesam.who)
            sesam.answer({})
        end
    end

    private

    def built(given, reached)
        Sesam::Web::SinatraExtension.bind(
            SinatraContractTest.application(reached), settings: given
        )
    end
end

# The contract on bare Rack: a RackMiddleware in front of a lambda, as
# a config.ru's Rack::Builder builds it.
class RackContractTest < Minitest::Test
    include FrontContract

    ROUTES = %w[/secret /plain /as].freeze

    def self.routed(env, reached)
        api = env.fetch(Sesam::Web::RackMiddleware::API)
        verb, path = env.values_at("REQUEST_METHOD", "PATH_INFO")
        reached << path if ROUTES.include?(path)
        status, headers, body = answered(api, verb, path)
        [status, headers, verb == "HEAD" ? [] : body]
    end

    def self.answered(api, verb, path)
        case [verb, path]
        in ["GET" | "HEAD", "/secret"]
            [200, {}, [api.answer({ user: api.user! })]]
        in ["GET" | "HEAD", "/plain"]
            [200, { "content-type" => "text/plain" }, ["plain"]]
        in ["POST", "/as"]
            api.sign_in("alice", how: "as", by: api.who)
            [200, { "set-cookie" => "pref=1" }, [api.answer({})]]
        else [404, {}, []]
        end
    end

    private

    def built(given, reached)
        downstream = ->(env) { RackContractTest.routed(env, reached) }
        middleware = Sesam::Web::RackMiddleware
        Rack::Builder.new do
            use(middleware, settings: given)
            run downstream
        end.to_app
    end
end

# The contract on Roda: the plugin configured in the class body, the
# head plugin answering HEAD, the whole tree gated.
class RodaContractTest < Minitest::Test
    include FrontContract

    def self.routed(routed)
        routed.get("secret") { routed.sesam.answer({ user: user!(routed) }) }
        routed.get("plain") do
            routed.scope.response["content-type"] = "text/plain"
            "plain"
        end
        routed.post("as") { as(routed) }
    end

    def self.user!(routed) = routed.sesam.user!

    def self.as(routed)
        routed.scope.response["set-cookie"] = "pref=1"
        routed.sesam.sign_in("alice", how: "as", by: routed.sesam.who)
        routed.sesam.answer({})
    end

    private

    def built(given, reached)
        klass = Class.new(Roda)
        klass.plugin :head
        klass.plugin Sesam::Web::RodaPlugin, settings: given
        klass.route do |routed|
            reached << routed.path
            RodaContractTest.routed(routed)
        end
        klass.freeze
    end
end
