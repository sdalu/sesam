# frozen_string_literal: true

require "front_contract"
require "rack/builder"
require "sesam/web/rack_middleware"
require "sesam/web/roda_plugin"
require "sesam/web/sinatra_extension"

# The contract (FrontContract) on Sinatra: the application registers
# sesam, writes no gate of its own, and is bound last.
class SinatraContractTest < Minitest::Test
    include FrontContract

    # Rack::Protection's PathTraversal resolves a path before sesam
    # matches it, as docs/fronts.md says of a proxy filtering by path;
    # an encoded letter is left as it is.
    def test_a_path_resolved_by_sinatra_s_protection_is_sesam_s
        %w[//session /./session /x/../session /%2e/session
           /%2fsession].each do |path|
            assert_equal "no-store", asked(path)["cache-control"], path
        end
        assert_nil asked("/%73ession")["cache-control"]
    end

    # The headers GET `path` is answered from the LAN, `path` as sent.
    def asked(path)
        env = Rack::MockRequest.env_for("https://#{HOST}/",
                                        "REMOTE_ADDR" => LAN)
        app.call(env.merge("PATH_INFO" => path))[1]
    end

    # The application's class, its routes noting their path in
    # `reached`.
    def self.application(reached)
        Class.new(Sinatra::Base) do
            register Sesam::Web::SinatraExtension
            # sesam refuses a cross-site write itself (same_origin!).
            set :protection, except: :json_csrf
            set :host_authorization, { permitted_hosts: [] }
            # Production's: an exception answered by Sinatra, a 500.
            set :show_exceptions, false
            set :raise_errors, false
            SinatraContractTest.noted(self, reached)
            SinatraContractTest.routes(self)
            SinatraContractTest.cached(self)
        end
    end

    # `reached` noted by a filter, which runs once sesam admitted.
    def self.noted(app, reached)
        app.before { reached << request.path_info }
    end

    # /broken; /cached, its cache policy set by a filter after its
    # route; /late (#late); /tagged (#tagged); /unchanged; a not-found
    # block
    # answering by the Api.
    def self.cached(app)
        late(app)
        tagged(app)
        unchanged(app)
        app.not_found { sesam.answer({ found: false }) }
        app.post("/broken") { FrontCalls.broken!(sesam) }
        app.get("/cached") { sesam.answer({ user: sesam.user! }) }
        app.after("/cached") { cache_control :public }
    end

    # /late, a filter after its route setting its own Content-Type and
    # signing its caller in.
    def self.late(app)
        app.post("/late") { sesam.answer({}) }
        app.after("/late") do
            content_type "text/plain"
            sesam.sign_in("alice", how: "as", by: sesam.who)
        end
    end

    # /tagged, answered by the Api, then its ETag checked (Sinatra's
    # etag: a 304 halted to an If-None-Match of it).
    def self.tagged(app)
        app.get("/tagged") do
            answer = sesam.answer({})
            etag "v1"
            answer
        end
    end

    # /unchanged, answered by the Api, then a 304 whose body streams;
    # and /upgraded.
    def self.unchanged(app)
        app.get("/unchanged") do
            sesam.answer({})
            halt [304, {}, FrontCalls::STREAMED]
        end
        app.get("/upgraded") { halt FrontCalls.upgraded(sesam) }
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

    ROUTES = %w[/secret /plain /as /cached /broken /late].freeze

    def self.routed(env, reached)
        api = env.fetch(Sesam::Web::RackMiddleware::API)
        verb, path = env.values_at("REQUEST_METHOD", "PATH_INFO")
        reached << path if ROUTES.include?(path)
        FrontCalls.broken!(api) if path == "/broken"
        return tagged(env, api) if path == "/tagged"
        return unchanged(api) if path == "/unchanged"
        return FrontCalls.upgraded(api) if path == "/upgraded"
        status, headers, body = answered(api, verb, path)
        [status, headers, verb == "HEAD" ? [] : body]
    end

    # /tagged: {} by the Api, then its ETag checked, a 304 to an
    # If-None-Match of it.
    def self.tagged(env, api)
        answer = api.answer({})
        tag = { "etag" => '"v1"' }
        return [304, tag, []] if env["HTTP_IF_NONE_MATCH"] == tag["etag"]
        [200, tag, [answer]]
    end

    # /unchanged: {} by the Api, then a 304 whose body streams.
    def self.unchanged(api)
        api.answer({})
        [304, {}, FrontCalls::STREAMED]
    end

    def self.answered(api, verb, path)
        case [verb, path]
        in ["GET" | "HEAD", "/secret" | "/cached"]
            [200, {}, [api.answer({ user: api.user! })]]
        in ["GET" | "HEAD", "/plain"]
            [200, { "content-type" => "text/plain" }, ["plain"]]
        in ["POST", "/late"] then [200, {}, [api.answer({})]]
        in ["POST", "/as"] then as(api)
        else [404, {}, [api.answer({ found: false })]]
        end
    end

    # /as: a cookie of its own, then its caller signed in as alice.
    def self.as(api)
        api.sign_in("alice", how: "as", by: api.who)
        [200, { "set-cookie" => "pref=1" }, [api.answer({})]]
    end

    # The application's filter: /cached's answer, once its route
    # answered, given Cache-Control: public.
    class Cached
        def initialize(app)
            @app = app
        end

        def call(env)
            status, headers, body = @app.call(env)
            cached = env["PATH_INFO"] == "/cached"
            headers["cache-control"] = "public" if cached
            [status, headers, body]
        end
    end

    # The application's filter for /late: once its route answered, its
    # own Content-Type, then its caller signed in.
    class Late
        def initialize(app)
            @app = app
        end

        def call(env)
            status, headers, body = @app.call(env)
            if env["PATH_INFO"] == "/late"
                headers["content-type"] = "text/plain"
                api = env.fetch(Sesam::Web::RackMiddleware::API)
                api.sign_in("alice", how: "as", by: api.who)
            end
            [status, headers, body]
        end
    end

    private

    def built(given, reached)
        downstream = ->(env) { RackContractTest.routed(env, reached) }
        middleware = Sesam::Web::RackMiddleware
        Rack::Builder.new do
            use(middleware, settings: given)
            use Cached
            use Late
            run downstream
        end.to_app
    end
end

# The contract on Roda: the plugin configured in the class body, the
# head plugin answering HEAD, the hooks plugin's after hook the
# application's filter, the whole tree gated.
class RodaContractTest < Minitest::Test
    include FrontContract

    def self.routed(routed)
        routed.get("secret") { user(routed) }
        routed.get("cached") { user(routed) }
        routed.get("plain") { plain(routed) }
        routed.post("as") { as(routed) }
        routed.post("broken") { FrontCalls.broken!(routed.sesam) }
        routed.post("late") { routed.sesam.answer({}) }
        not_modified(routed)
    end

    # /tagged (#tagged) and /unchanged (#unchanged), each a 304, and
    # /upgraded, a 101.
    def self.not_modified(routed)
        routed.get("tagged") { tagged(routed) }
        routed.get("unchanged") { unchanged(routed) }
        routed.get("upgraded") do
            routed.halt(FrontCalls.upgraded(routed.sesam))
        end
    end

    def self.plain(routed)
        routed.scope.response["content-type"] = "text/plain"
        "plain"
    end

    # /tagged: {} by the Api, then its ETag checked (the caching
    # plugin's etag: a 304 halted to an If-None-Match of it).
    def self.tagged(routed)
        answer = routed.sesam.answer({})
        routed.etag("v1")
        answer
    end

    # /unchanged: {} by the Api, then a 304 whose body streams.
    def self.unchanged(routed)
        routed.sesam.answer({})
        routed.halt([304, {}, FrontCalls::STREAMED])
    end

    def self.user!(routed) = routed.sesam.user!

    # The caller's user, answered (GET /secret, GET /cached).
    def self.user(routed) = routed.sesam.answer({ user: user!(routed) })

    # /cached's cache policy, set by an after hook; /late's own
    # Content-Type, then its caller signed in, by another; /tagged's
    # ETag checked by the caching plugin (#tagged).
    def self.cached(klass)
        klass.plugin :hooks
        klass.plugin :caching
        klass.after do |answer|
            cached = request.path == "/cached"
            answer[1]["cache-control"] = "public" if cached
        end
        klass.after { |answer| RodaContractTest.late(request, answer) }
    end

    def self.late(routed, answer)
        return unless routed.path == "/late"
        answer[1]["content-type"] = "text/plain"
        routed.sesam.sign_in("alice", how: "as", by: routed.sesam.who)
    end

    def self.as(routed)
        routed.scope.response["set-cookie"] = "pref=1"
        routed.sesam.sign_in("alice", how: "as", by: routed.sesam.who)
        routed.sesam.answer({})
    end

    private

    def built(given, reached)
        klass = Class.new(Roda)
        klass.plugin :head
        klass.plugin(:not_found) { request.sesam.answer({ found: false }) }
        RodaContractTest.cached(klass)
        klass.plugin Sesam::Web::RodaPlugin, settings: given
        klass.route do |routed|
            reached << routed.path
            RodaContractTest.routed(routed)
        end
        klass.freeze
    end
end
