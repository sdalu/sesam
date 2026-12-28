# frozen_string_literal: true

require "front_rules"
require "rack/builder"
require "sesam/web/rack_middleware"
require "sesam/web/roda_plugin"
require "sesam/web/sinatra_extension"

# The rules (FrontErrorRules) on Sinatra: the steps its filters, the
# error blocks its own, FrontSteps used by the class.
# The application of SinatraRulesTest, its filters, routes and error
# blocks.
module SinatraRules
    # FrontSteps, as the Sinatra and the Roda applications use them.
    STEPS = [FrontSteps::Reading, FrontSteps::Rescuing, FrontSteps::Keeping,
             FrontSteps::Retrying, FrontSteps::Raising, FrontSteps::Copying,
             FrontSteps::Publishing, FrontSteps::Swapping].freeze

    # The application, a body's close noted in `reached`
    # (GET /proxied/closed).
    def self.application(reached)
        Class.new(Sinatra::Base) do
            set :reached, reached
            register Sesam::Web::SinatraExtension
            SinatraRules.production(self)
            SinatraRules.calling(self)
            SinatraRules.steps(self)
            SinatraRules.routes(self)
            SinatraErrors.errors(self)
        end
    end

    # The class's own call!, refusing past its dispatch (super) for
    # GET /called/refused.
    module Calling
        def call!(env)
            answer = super
            sesam.user! if env["PATH_INFO"] == "/called/refused"
            answer
        end
    end

    # Calling, and the routes past whose dispatch something refuses:
    # GET /called/refused (signed in, then answered; Calling refusing),
    # GET /bodiless/handled (an IOError, whose error block answers a
    # 204, SinatraErrors.bodiless; an after filter refusing).
    def self.calling(app)
        app.include Calling
        app.after("/bodiless/handled") { sesam.user! }
        app.get("/bodiless/handled") { raise IOError }
        app.get("/called/refused") do
            FrontRules.signed!(sesam)
            sesam.answer({})
        end
    end

    # Production's settings, sesam refusing cross-site writes itself.
    def self.production(app)
        app.set :protection, except: :json_csrf
        app.set :host_authorization, { permitted_hosts: [] }
        app.set :show_exceptions, false
        app.set :raise_errors, false
    end

    def self.steps(app)
        STEPS.each { app.use it }
        app.before("/before/*") { SinatraRules.before(self) }
        afters(app)
    end

    def self.afters(app)
        app.after("/after/*") { SinatraRules.published(self) }
        app.after("/rescued/raised") { FrontRules.signed!(sesam) }
        %w[/handled/* /stood /late/*].each do |path|
            app.after(path) { FrontLate.sinatra(sesam, request.path_info) }
        end
        app.after("/proxied/*") { SinatraErrors.proxied(self) }
        app.after("/handled/redirected") { redirect "/" }
    end

    # The after filter of /after/...: a cache policy, then a sign-in.
    def self.published(app)
        app.headers "cache-control" => "public"
        FrontRules.signed!(app.sesam)
    end

    def self.before(app)
        path = app.request.path_info
        return FrontRules.limited!(app.sesam) if path == "/before/limited"
        FrontRules.signed!(app.sesam)
        app.halt 202 if path == "/before/halted"
        app.redirect "/" if path == "/before/redirected"
    end

    def self.routes(app)
        app.post("/refused") { FrontRules.refusing!(sesam) }
        app.post("/before/refused") { sesam.user! }
        tabled(app)
        app.post("/swapped/streamed") { FrontSteps.streamed(sesam) }
        answering(app)
        SinatraErrors.failing(app)
    end

    # FrontRoutes' routes, `again` the instance's call.
    def self.tabled(app)
        FrontRoutes::TABLE.each do |(verb, path), act|
            app.public_send(verb.downcase, path) do
                act.call(sesam, env, ->(given) { call(given) })
            end
        end
    end

    # A body whose every close is noted in `reached`, then refuses by
    # `api`.
    class Refusing
        def initialize(api, reached)
            @api = api
            @reached = reached
        end

        def each; end

        def close
            @reached << :closed
            @api.user!
        end
    end

    def self.answering(app)
        app.get("/bodiless") do
            status 204
            body Refusing.new(sesam, settings.reached)
        end
        copied(app)
        app.post("/rescued/late") do
            FrontRules.signed!(sesam)
            sesam.answer({})
        end
    end
end

# POST /copied/...: the body, the route's entry noted.
def SinatraRules.copied(app)
    app.post("/copied/:how") do
        FrontRules.routed(env)
        sesam.answer(sesam.body)
    end
end

# The routes of SinatraRules that fail, and its error blocks.
module SinatraErrors
    def self.failing(app)
        app.get("/proxied/closed") do
            Rack::BodyProxy.new(["closing"]) { settings.reached << :closed }
        end
        app.get("/proxied/twice") do
            body Closing.new(settings.reached)
            sesam.user!
        end
        rescued(app)
    end

    def self.rescued(app)
        app.get("/handled/*") do
            FrontErrorRules.raising(sesam, request.path_info)
        end
        app.get("/rescued/raised") { raise IOError }
        app.get("/rescued/missing") { halt 404 }
        app.get("/rescued/halted") do
            FrontRules.signed!(sesam)
            halt 500
        end
    end

    def self.errors(app)
        app.error(IOError) { SinatraErrors.handled(self) }
        app.not_found do
            FrontErrorRules.status(sesam, request.path_info)
        end
        app.error(500) { FrontErrorRules.status(sesam, request.path_info) }
    end

    # The paths whose error block refuses.
    REFUSING = %r{\A/handled/re(?:fusing|directed)\z}

    # The error block of an IOError, by path.
    def self.handled(app)
        api = app.sesam
        path = app.request.path_info
        return closing(app, api, path) if [CLOSING, BODILESS].include?(path)
        case path
        when "/handled/signed", PLAIN then FrontRules.signed!(api)
        when REFUSING then FrontRules.refusing!(api)
        when "/handled/halted" then halted(app, api)
        when "/rescued/raised" then raise FrontCalls::Broken
        end
        path == PLAIN ? "handled" : api.answer({})
    end

    # The path whose error block signs in, then answers a text of its
    # own: the sign-in its last write.
    PLAIN = "/handled/plain"

    # The path whose error block answers a body refusing as it closes.
    CLOSING = "/handled/closing"

    # The path whose error block answers a 204 (#bodiless).
    BODILESS = "/bodiless/handled"

    # The error block's answer of CLOSING or BODILESS.
    def self.closing(app, api, path)
        return bodiless(app) if path == BODILESS
        FrontErrorRules.refusing(api, app.env)
    end

    # A 204 whose body's every close is noted (:closed): no BodyProxy,
    # which closes once whoever asks.
    def self.bodiless(app)
        app.status 204
        Closing.new(app.settings.reached)
    end

    # A body noting each close in `reached`.
    Closing = Struct.new(:reached) do
        def each; end
        def close = reached << :closed
    end

    def self.halted(app, api)
        FrontRules.signed!(api)
        app.halt 503, api.answer({})
    end

    # The paths whose after step refuses: /proxied/closed, past the
    # route's body; /proxied/twice, past the route's refusal too.
    TWICE = %w[/proxied/closed /proxied/twice].freeze

    # The after step of /proxied/...: a body swapped in, whose close
    # signs in, or refuses.
    def self.proxied(app)
        api = app.sesam
        return api.user! if TWICE.include?(app.request.path_info)
        app.body(FrontErrorRules.proxy(api, app.env))
    end
end

class SinatraRulesTest < Minitest::Test
    include FrontErrorRules
    include FrontSwapped
    include FrontWithin
    include FrontOnce
    include FrontTransacted
    include FrontLate
    include FrontCopies
    include FrontPublished
    include FrontReading
    include FrontNested

    # A 204's body Sinatra closes as it finishes the answer, its close
    # refusing: closed once, an AnswerError, which leaves the front.
    def test_a_bodiless_answer_s_refusing_close_is_an_answer_error
        got = call("GET", "/bodiless", peer: LAN)
        assert_equal [500, "Sesam::Web::AnswerError", [:closed]],
                     [got.status, got.headers["x-rescued"], @reached]
    end

    # The class's own call! refusing past its dispatch, which Sinatra's
    # (super) answered: sesam's refusal, no sign-in of the route's on
    # it, not the AnswerError of a body's close.
    def test_a_call_s_refusal_past_its_dispatch_is_sesam_s
        got = call("GET", "/called/refused", peer: LAN)
        assert_refused_alone got, FrontRules::PROOF
        assert_tried
    end

    # An error block's 204, its body closeable, then an after filter's
    # refusal: sesam's refusal, the body closed once, though Sinatra
    # closed it as it finished the 204.
    def test_an_error_block_s_bodiless_answer_refused_is_closed_once
        assert_refused_alone call("GET", "/bodiless/handled", peer: LAN)
        assert_equal [:closed], @reached
    end

    # Every body a refusal displaced is closed, once, however many
    # refusals follow: GET /proxied/twice, a route's body (noting each
    # close: no BodyProxy, which closes once whoever asks), then its
    # refusal, then an after filter's.
    def test_a_body_two_refusals_displaced_is_closed_once
        assert_refused_alone call("GET", "/proxied/twice", peer: LAN)
        assert_equal [:closed], @reached
    end

    # An error block's refusal is kept before the after filters run: one
    # redirecting past it (a halt, which would replace an exception
    # leaving the block) changes nothing of it. GET /handled/redirected:
    # an error block signing in, then refusing, an after filter
    # redirecting.
    def test_an_error_block_s_refusal_stands_past_an_after_filter_s_halt
        got = call("GET", "/handled/redirected", peer: LAN)
        assert_refused_alone got, FrontRules::PROOF
    end

    private

    def built(given, reached)
        Sesam::Web::SinatraExtension.bind(
            SinatraRules.application(reached), settings: given
        )
    end
end

# The rules (FrontRules) on bare Rack: Rescuing outside
# RackMiddleware, the other steps behind it, the before and after
# steps a middleware's (Stepping); and what is bare Rack's own, where
# the dispatch is the call of what stands behind RackMiddleware:
#
#   POST /rescued/broken   the Api noted in `reached`, signed in, then
#                          Broken raised
#   POST /rescued/script   the same, a ScriptError raised (no
#                          StandardError)
#   GET  /bodiless         a 204 whose body's close signs in
class RackRulesTest < Minitest::Test
    include FrontRules
    include FrontSwapped
    include FrontWithin
    include FrontOnce
    include FrontTransacted
    include FrontLate

    API = Sesam::Web::RackMiddleware::API

    # An exception leaving the application takes back what its request
    # wrote, none left pending.
    def test_an_exception_leaving_the_application_takes_its_writes_back
        got = call("POST", "/rescued/broken", {}, peer: LAN)
        request = @reached.first.instance_variable_get(:@request)
        assert_equal [500, 0], [got.status, request.output.pending]
    end

    # So does one that is no StandardError.
    def test_a_script_error_leaving_the_application_takes_its_writes_back
        assert_raises(NotImplementedError) do
            call("POST", "/rescued/script", {}, peer: LAN)
        end
        request = @reached.first.instance_variable_get(:@request)
        assert_equal 0, request.output.pending
    end

    # So does an AnswerError the refusal's renderer makes, refusing as
    # it renders the refusal of a route that signed in.
    def test_an_answer_error_rendering_a_refusal_takes_its_writes_back
        reached = []
        @app = Sesam::Web::RackMiddleware.new(
            RackRulesTest.refusing(reached), settings:, replies: Rerefusing.new
        )
        assert_raises(Sesam::Web::AnswerError) do
            call("POST", "/refused", {}, peer: LAN)
        end
        request = reached.first.instance_variable_get(:@request)
        assert_equal 0, request.output.pending
    end

    # A renderer refusing as it renders a refusal.
    class Rerefusing < Sesam::Web::Replies
        def refusal(ctx, _failed) = ctx.api.refuse(403, :user_required)
    end

    # An application noting its Api in `reached`, then signing in and
    # refused.
    def self.refusing(reached)
        lambda do |env|
            reached << env.fetch(API)
            FrontRules.refusing!(env.fetch(API))
        end
    end

    # An Api used once its request's dispatch ended (one a middleware
    # outside the front kept, GET /kept) is an AnswerError, not a
    # refusal; one a streamed body uses (GET /streamed, signing in as
    # the body is read) too, not a write dropped.
    def test_an_api_used_past_its_request_is_an_answer_error
        assert_answer_error call("GET", "/kept", peer: LAN),
                            /api\.user! once its request was answered/
    end

    def test_an_api_a_streamed_body_uses_is_an_answer_error
        error = assert_raises(Sesam::Web::AnswerError) do
            call("GET", "/streamed", peer: LAN)
        end
        assert_match(/api\.sign_in once its request was answered/,
                     error.message)
    end

    # So is one a renderer of sesam's own route kept (GET /session):
    # that route's request ends with its answer.
    def test_an_api_a_renderer_kept_is_past_its_dispatch
        kept = []
        replies = Kept.new(kept)
        @app = Sesam::Web::RackMiddleware.new(->(_) {}, settings:, replies:)
        assert_equal 200, call("GET", "/session", peer: LAN).status
        assert_raises(Sesam::Web::AnswerError) { kept.first.user! }
    end

    # A renderer keeping the Api of each answer it renders in `kept`.
    class Kept < Sesam::Web::Replies
        def initialize(kept)
            super()
            @kept = kept
        end

        def answer(ctx, data)
            @kept << ctx.api
            super
        end
    end

    # A refusal raised behind a middleware passes through it as an
    # exception, as bare Rack has it: Publishing writes nothing over it,
    # and RackMiddleware answers it.
    def test_a_refusal_passes_a_middleware_behind_the_front_unanswered
        assert_refused_alone call("GET", "/published", peer: LAN)
        assert_empty @reached
    end

    # An answer with no body is disposed of before the writes are:
    # what its body's close wrote reaches it.
    def test_a_bodiless_answer_carries_what_its_body_s_close_wrote
        got = call("GET", "/bodiless", peer: LAN)
        assert_equal [204, SESSION], [got.status, cookie(got)]
    end

    def self.routed(env, reached)
        api = env.fetch(API)
        act = FrontRoutes.act(env)
        return FrontRoutes.answer(act.call(api, env, nil)) if act
        own(env["PATH_INFO"], api, reached) || failing(env, api)
    end

    # bare Rack's own routes, nil for another.
    def self.own(path, api, reached)
        case path
        when "/rescued/broken", "/rescued/script"
            reached << api
            FrontRules.signed!(api)
            raise path.end_with?("script") ? NotImplementedError : FrontCalls::Broken
        when "/bodiless"
            [204, {}, Rack::BodyProxy.new([]) { FrontRules.signed!(api) }]
        when "/streamed" then [200, {}, Enumerator.new { streamed(api, it) }]
        when "/swapped/streamed" then FrontSteps.streamed(api)
        end
    end

    # A streamed body's text, its caller signed in as it is read.
    def self.streamed(api, out)
        FrontRules.signed!(api)
        out << "streamed"
    end

    def self.failing(env, api)
        case env["PATH_INFO"]
        when "/refused" then FrontRules.refusing!(api)
        when "/rescued/late"
            FrontRules.signed!(api)
            [200, {}, [api.answer({})]]
        else api.user!
        end
    end

    # The before step of /before/... and the after step of /after/...:
    # a sign-in, before the application, short-circuiting it for a
    # halt or a redirect, or once it ran, whatever it raised; and
    # FrontLate's after step of /late/....
    class Stepping < FrontSteps::Step
        def call(env)
            path = env["PATH_INFO"]
            return after(env) if path.start_with?("/after/")
            return late(env) if path.start_with?("/late/")
            return @app.call(env) unless path.start_with?("/before/")
            before(env, path)
        end

        def before(env, path)
            return limited(env) if path == "/before/limited"
            FrontRules.signed!(env.fetch(API))
            case path
            when "/before/halted" then [202, {}, []]
            when "/before/redirected" then [302, { "location" => "/" }, []]
            else @app.call(env)
            end
        end

        def late(env)
            answer = @app.call(env)
            FrontLate.after(env.fetch(API), env["PATH_INFO"])
            answer
        end

        def limited(env)
            FrontRules.limited!(env.fetch(API))
            @app.call(env)
        end

        def after(env)
            answer = @app.call(env)
            answer[1]["cache-control"] = "public"
            answer
        ensure
            FrontRules.signed!(env.fetch(API))
        end
    end

    private

    def built(given, reached)
        steps = [FrontSteps::Raising, FrontSteps::Copying,
                 FrontSteps::Publishing, FrontSteps::Swapping, Stepping]
        Rack::Builder.new do
            use FrontSteps::Rescuing
            use FrontSteps::Keeping
            use(Sesam::Web::RackMiddleware, settings: given)
            steps.each { use it }
            run ->(env) { RackRulesTest.routed(env, reached) }
        end.to_app
    end
end

# The error_handler block of RodaRulesTest's application.
module RodaErrors
    # The path whose block signs in, then answers a text of its own.
    PLAIN = SinatraErrors::PLAIN

    # error_handler's block, by path; raising again else.
    def self.handled(app, error)
        api = app.request.sesam
        case app.request.path
        when "/handled/refused", "/handled/raising", "/handled/dropped" then nil
        when "/handled/signed", PLAIN then FrontRules.signed!(api)
        when "/handled/refusing" then FrontRules.refusing!(api)
        when "/handled/halted" then halted_handling(app, api)
        when SinatraErrors::CLOSING then closing_handling(app, api)
        else raise error
        end
        app.request.path == PLAIN ? "handled" : api.answer({})
    end

    def self.closing_handling(app, api)
        app.request.halt([500, {}, FrontErrorRules.refusing(api, app.env)])
    end

    def self.halted_handling(app, api)
        FrontRules.signed!(api)
        app.request.halt([503, {}, [api.answer({})]])
    end
end

# The rules (FrontErrorRules) on Roda: the steps its hooks, the error
# blocks error_handler's and status_handler's, FrontSteps used by the
# class.
class RodaRulesTest < Minitest::Test
    include FrontErrorRules
    include FrontSwapped
    include FrontWithin
    include FrontCopies
    include FrontPublished
    include FrontReading
    include FrontNested
    include FrontOnce
    include FrontTransacted
    include FrontLate

    # The error an after hook raised past sesam's answer, which stands,
    # is written to rack.errors, for the server's log.
    def test_an_after_hook_s_error_past_sesam_s_answer_is_logged
        got = call("GET", "/stood", peer: LAN)
        assert_match(/IOError .*which stands/, got.errors)
    end

    # FrontRoutes' route of `r`, nil for none, `again` the class's
    # call.
    def self.tabled(r)
        act = FrontRoutes.act(r.env) or return
        again = ->(given) { r.scope.class.call(given) }
        answer = act.call(r.sesam, r.env, again)
        answer.is_a?(Array) ? r.halt(answer) : answer
    end

    def self.routed(r)
        api = r.sesam
        r.post("refused") { FrontRules.refusing!(api) }
        r.post("before/refused") { api.user! }
        r.post(%r{copied/(?:body|twice|after)}) do
            FrontRules.routed(r.env)
            api.answer(api.body)
        end
        r.post("rescued/late") { late(api) }
        failing(r)
        r.get(REFUSED) { api.user! }
    end

    def self.failing(r)
        r.post("swapped/streamed") { r.halt(FrontSteps.streamed(r.sesam)) }
        r.get("rescued/halted") { halted(r) }
        r.get("proxied/closed") { r.halt([200, {}, closing(r)]) }
        r.get(%r{(?:handled/.*|rescued/raised)}) do
            FrontErrorRules.raising(r.sesam, r.path)
        end
    end

    # The paths whose route refuses.
    REFUSED = %r{(?:after/refused|copied/secret|published|proxied/.*|stood)}

    def self.late(api)
        FrontRules.signed!(api)
        api.answer({})
    end

    # A body noting its close in the class's `reached`.
    def self.closing(r)
        Rack::BodyProxy.new(["closing"]) { r.scope.opts[:reached] << :closed }
    end

    # A 500 with no body, its status handler's to answer.
    def self.halted(r)
        FrontRules.signed!(r.sesam)
        r.scope.response.status = 500
        nil
    end

    def self.before(app)
        path = app.request.path
        return unless path.start_with?("/before/")
        return FrontRules.limited!(app.request.sesam) if
            path == "/before/limited"
        FrontRules.signed!(app.request.sesam)
        app.request.halt([202, {}, []]) if path == "/before/halted"
        app.request.redirect("/") if path == "/before/redirected"
    end

    # The after hook: on the tree's answer, or (nil) none.
    def self.after(app, answer)
        api = app.request.sesam
        path = app.request.path
        return FrontRules.signed!(api) if !answer && path == "/rescued/raised"
        return unless answer
        return FrontLate.after(api, path) if path.start_with?("/late/")
        return published(api, answer) if path.start_with?("/after/")
        answered(api, app.env, answer)
    end

    # The after hook of /after/...: a cache policy over the tree's
    # `answer`, then a sign-in.
    def self.published(api, answer)
        answer[1]["cache-control"] = "public"
        FrontRules.signed!(api)
    end

    # The after hook on the tree's `answer` to `env`.
    def self.answered(api, env, answer)
        path = env["PATH_INFO"]
        FrontErrorRules.after(api, path)
        return api.user! if path == "/proxied/closed"
        return unless path.start_with?("/proxied/")
        answer[2] = FrontErrorRules.proxy(api, env)
    end

    def self.handlers(klass)
        klass.plugin :hooks
        klass.plugin :status_handler
        [404, 500].each do |code|
            klass.status_handler(code) do
                FrontErrorRules.status(request.sesam, request.path)
            end
        end
        klass.plugin(:error_handler) { RodaErrors.handled(self, it) }
        steps(klass)
    end

    def self.steps(klass)
        SinatraRules::STEPS.each { klass.use it }
        klass.before { RodaRulesTest.before(self) }
        klass.after { |answer| RodaRulesTest.after(self, answer) }
    end

    private

    def built(given, reached)
        klass = Class.new(Roda)
        klass.opts[:reached] = reached
        RodaRulesTest.handlers(klass)
        klass.plugin Sesam::Web::RodaPlugin, settings: given
        klass.route { |r| RodaRulesTest.tabled(r) || RodaRulesTest.routed(r) }
        klass.freeze
    end
end

# FrontLate on Roda with no middleware (no `use`), its after hooks and
# error_handler RodaRulesTest's; and an error_handler's refusal past a
# sign-in it made (GET /handled/refusing, FrontErrorRules').
class RodaBareRulesTest < Minitest::Test
    include FrontLate

    def call(verb, path, body = nil, **)
        FrontRules.signing.clear
        super
    end

    def test_an_error_handler_s_refusal_past_a_sign_in_is_sesam_s_alone
        assert_refused_alone call("GET", "/handled/refusing", peer: LAN),
                             FrontRules::PROOF
        assert_tried
    end

    private

    def built(given, reached)
        klass = Class.new(Roda)
        klass.opts[:reached] = reached
        klass.plugin :hooks
        klass.plugin(:error_handler) { RodaErrors.handled(self, it) }
        klass.after { |answer| RodaRulesTest.after(self, answer) }
        klass.plugin Sesam::Web::RodaPlugin, settings: given
        klass.route { |r| RodaRulesTest.tabled(r) || RodaRulesTest.routed(r) }
        klass.freeze
    end
end

# An after hook's exception past sesam's answer on Roda where
# error_handler rescues none of its class (classes: ArgumentError
# alone): the refusal stands all the same, the error logged. GET
# /stood: refused, then an after hook raising IOError.
class RodaNarrowHandlerTest < Minitest::Test
    include FrontCalls

    def test_an_after_hook_s_error_error_handler_leaves_is_logged
        got = call("GET", "/stood", peer: LAN)
        assert_equal [403, "user_required"], said(got)
        assert_match(/IOError .*which stands/, got.errors)
    end

    private

    def built(given, _)
        klass = Class.new(Roda)
        klass.plugin(:error_handler, classes: [ArgumentError]) { "handled" }
        klass.plugin :hooks
        klass.after { |answer| raise IOError if answer }
        klass.plugin Sesam::Web::RodaPlugin, settings: given
        klass.route { |r| r.get("stood") { r.sesam.user! } }
        klass.freeze
    end
end

# A Roda child mounting its configured parent (r.run) dispatches its
# request a second time: an AnswerError before the parent's route
# runs, whichever class names it.
class RodaMountedParentTest < Minitest::Test
    include FrontCalls

    def test_a_child_mounting_its_parent_is_an_answer_error
        error = assert_raises(Sesam::Web::AnswerError) do
            call("GET", "/parent", peer: LAN)
        end
        assert_match(/was dispatched again/, error.message)
        assert_empty @reached
    end

    private

    def built(given, reached)
        parent = Class.new(Roda)
        parent.plugin Sesam::Web::RodaPlugin, settings: given
        parent.route do |r|
            reached << :parent
            r.sesam.answer({})
        end
        child = Class.new(parent)
        child.plugin Sesam::Web::RodaPlugin, settings: given
        child.route { |r| r.run(parent.freeze) }
        child.freeze
    end
end

# A Roda route rescuing the limit's 429, then halting with an answer of
# its own (a plain Hash of headers, Roda's): the Retry-After the
# refusal owned, pending still, reaches it by a lowercase name, as
# Rack asks (Rack::Lint). POST /limited/handled, by alice.
class RodaRescuedLimitTest < Minitest::Test
    include FrontCalls
    include FrontRuleAsserts

    def test_a_header_a_rescued_refusal_owned_is_named_lowercase
        got = call("POST", "/limited/handled", {}, **alice)
        assert_equal [202, "handled", true],
                     [got.status, got.body, got.headers.key?("retry-after")]
    end

    # The limit's 429 rescued, then a 202 of the route's own.
    def self.handled(r)
        FrontRules.limited!(r.sesam)
    rescue Sesam::Web::Refused
        r.halt([202, {}, ["handled"]])
    end

    private

    def built(given, _)
        klass = Class.new(Roda)
        klass.plugin Sesam::Web::RodaPlugin, settings: given
        klass.route do |r|
            r.post("limited/handled") { RodaRescuedLimitTest.handled(r) }
        end
        klass.freeze
    end
end

# A Roda middleware (`use`) rewriting an admitted request's path onto
# one of sesam's routes (POST /login to POST /session/password), then
# setting a cache policy and a cookie of its own on what it answers:
# that route's refusal (a wrong password) is sesam's as made, none of
# the middleware's writes on it.
class RodaRewrittenTest < Minitest::Test
    include FrontCalls
    include FrontRuleAsserts

    # POST /login passed on as POST /session/password, its answer
    # given Cache-Control: public and a cookie of its own.
    class Rewriting < FrontSteps::Step
        def call(env)
            return @app.call(env) unless env["PATH_INFO"] == "/login"
            status, headers, body = @app.call(env.merge("PATH_INFO" =>
                                                      "/session/password"))
            headers["cache-control"] = "public"
            headers["set-cookie"] = "mine=1"
            [status, headers, body]
        end
    end

    def test_a_route_of_sesam_s_a_middleware_rewrote_onto_refuses_alone
        got = call("POST", "/login", { name: "alice", password: "no" },
                   peer: LAN)
        assert_refused_alone got, "sign_in_refused"
    end

    private

    def built(given, _)
        klass = Class.new(Roda)
        klass.use Rewriting
        klass.plugin Sesam::Web::RodaPlugin, settings: given
        klass.route { |r| r.sesam.answer({}) }
        klass.freeze
    end
end
