# frozen_string_literal: true

begin
    require "roda"
rescue LoadError
    raise LoadError, "sesam/web/roda_plugin needs the roda gem: " \
                     "add it to the application's Gemfile"
end

require "sesam/web"

module Sesam
    module Web
        # sesam's front for Roda: `plugin Sesam::Web::RodaPlugin,
        # settings:, hooks:, replies:` in the application's class body,
        # before it is frozen, makes the Endpoint (the whole check of the
        # Settings, the hooks and the renderer) and publishes it on that
        # class. It wraps the main route (Gated, ahead of every plugin's
        # own): a request for one of sesam's routes is the Endpoint's to
        # answer (Endpoint#call: the gate, the route, its refusal,
        # no-store) before the routing tree, or any before hook, runs;
        # every other request is admitted first (same_origin!, then
        # admit!), so that no route of the tree can forget the gate; a
        # Refused raised in the tree is answered as sesam's refusal
        # (Request#refused) before error_handler sees it. The tree
        # reaches the request's Api as `r.sesam`.
        #
        # A route that must answer a caller not signed in (a recovery
        # link's landing page) is no route of this class's: it is
        # another application, mounted beside it in config.ru, which
        # sesam does not gate:
        #
        #   map("/welcome") { run WelcomePage }
        #   run App.freeze
        module RodaPlugin
            # The class's instance variable holding its Endpoint: an
            # instance variable of the class alone, never an opts entry,
            # which a subclass inherits, so that a subclass is not served
            # by its parent's.
            MARK = :@sesam_endpoint

            # `app` served by the Endpoint made of `settings`, `hooks` and
            # `replies` (Endpoint.new: BindError naming the first
            # failure), `r.sesam` its own, dispatched by Roda through the
            # gate (#served!). Gated is prepended and any Endpoint taken
            # away before the checks, so that a class failing them, the
            # first time or again, fails closed on every request rather
            # than serving its tree ungated or under the Endpoint it held
            # before. The arguments are taken by Endpoint.new, after that
            # (`given`: settings:, hooks:, replies:), so that one it does
            # not take (ArgumentError) leaves no Endpoint either. The rack
            # app Roda may have built before (Roda's @app, which `plugin`
            # forgets only once configure returned) is forgotten first,
            # so that a stack built ungated serves no request past a
            # configuration refused.
            def self.configure(app, *, **given)
                app.instance_variable_set(MARK, nil)
                app.instance_variable_set(:@app, nil)
                app.prepend(Gated)
                endpoint = Endpoint.new(*, settings: nil, **given)
                served!(app)
                app.instance_variable_set(MARK, endpoint)
            end

            # `klass` served as configured: its Endpoint (#endpoint), and
            # what #served! asks.
            def self.checked!(klass)
                endpoint(klass)
                served!(klass)
            end

            # `klass`'s requests reaching the gate: `r.sesam` sesam's own
            # (#own!), no instance call of its own nor of a plugin's
            # (#dispatched!), and no plugin :middleware (#unmiddled!).
            def self.served!(klass)
                own!(klass)
                dispatched!(klass)
                unmiddled!(klass)
            end

            # No plugin :middleware on `klass`: Roda serves such a class
            # through a subclass of its own (middleware_subclass), never
            # configured, which would refuse every request at request
            # time (BindError) rather than at boot.
            def self.unmiddled!(klass)
                plugins = ::Roda::RodaPlugins
                return unless plugins.const_defined?(:Middleware, false)
                return unless klass < plugins::Middleware::InstanceMethods
                raise BindError, "sesam: #{klass} loads plugin :middleware, " \
                                 "which serves it through a subclass sesam " \
                                 "never configured"
            end

            # The Endpoint `klass` (a request's application class) is
            # configured with; BindError naming it else: a class never
            # configured, a subclass among them, serves no route.
            def self.endpoint(klass)
                endpoint = klass.instance_variable_get(MARK)
                return endpoint if endpoint
                raise BindError, "sesam: #{klass} is not configured: its " \
                                 "class body loads plugin Sesam::Web::" \
                                 "RodaPlugin, settings: ..."
            end

            # The Request of `app`'s current request (`app` an instance
            # of the application's), made at its first call by its
            # class's Endpoint, or the one its class's middleware was
            # admitted by (#admitted), and kept in the env (Request::KEY)
            # for `app` alone, the instance compared by identity.
            def self.request(app)
                endpoint = endpoint(app.class)
                Refused.answers!(app.env)
                kept = app.env[Request::KEY] ||= {}.compare_by_identity
                kept[app] ||= admitted(app) || endpoint.request(app.request)
            end

            # The Request `app`'s class's middleware was admitted by
            # (Admitted), nil where none was, reading `app`'s env from
            # here on (Request#reach!), as a middleware may have passed
            # on another (a copy, its rack.input another): the tree reads
            # the request it is dispatched, as without middleware.
            def self.admitted(app)
                request = Admitted.held(app.env, app.class)
                request&.reach!(app.env)
                request
            end

            # `r.sesam` sesam's own (RequestMethods), never shadowed by
            # one of the application's.
            def self.own!(app)
                owner = app::RodaRequest.instance_method(:sesam).owner
                return if owner.equal?(RequestMethods)
                raise BindError, "sesam: #{app} defines its own r.sesam, " \
                                 "the method sesam's Api is reached by"
            end

            # `app`'s request (`routed`, its RodaRequest) answered behind
            # sesam: one of sesam's routes by the Endpoint, by the
            # request's one Request (#request), which an after hook's
            # r.sesam reaches too; any other admitted, then the tree (the
            # block) run, a halt of the tree's included, what its Api
            # wrote left for Answers.whole to write once every after hook ran;
            # a Refused answered as sesam's refusal (#refused). The
            # answer is thrown as a halt is, which Roda answers as it
            # is, sesam's own kept whole (Answers.kept!) past the after
            # hooks, every one marked thrown (Answers.thrown!).
            def self.gated(app, routed, &)
                request = request(app)
                answered = endpoint(app.class).call(app.env, request:)
                if answered
                    throw :halt, Answers.kept!(app, Answers.bodied(answered))
                end
                treed = treed(app, routed, request, &)
                throw :halt, Answers.thrown!(app, treed)
            rescue Refused => e
                throw :halt, Answers.kept!(app, refused(app, e))
            end

            # The Request of `app`'s current request (#request), nil
            # where none was made.
            def self.held(app) = app.env[Request::KEY]&.[](app)

            # sesam's refusal of `app`'s request for `failed` (a
            # Refused: Request#refused), its answer whole
            # (Answers.bodied), kept as made for Admitted
            # (Output#refusal!).
            def self.refused(app, failed)
                request = request(app)
                refused = request.output.refusal!(request.refused(failed))
                Refused.answered(app.env, Answers.bodied(refused))
            end

            # The tree's answer (a Rack triplet), its caller admitted
            # first, as Roda makes it of what the tree returned, or of
            # the halt the tree threw.
            def self.treed(app, routed, request)
                catch(:halt) do
                    request.same_origin!
                    request.admit!
                    routed.block_result(yield)
                    app.response.finish
                end
            end

            # Roda's dispatch through the gate: an instance call of the
            # class's or of a plugin's makes Roda 3.111 answer by its old
            # API (Roda#call), which never runs _roda_run_main_route, so
            # never Gated.
            def self.dispatched!(klass)
                return if klass.send(:use_new_dispatch_api?)
                raise BindError, "sesam: #{klass} defines an instance " \
                                 "call, which Roda dispatches around " \
                                 "sesam's gate: override " \
                                 "_roda_run_main_route instead"
            end

            # What a request answers past Roda's after hooks: sesam's own
            # answers kept whole, the application's with what its
            # request's Api wrote.
            module Answers
                # The env key holding sesam's answers to a request (#kept!),
                # each for the application instance it answered, compared by
                # identity, as its Request is (RodaPlugin.request): no instance
                # variable of the application's.
                WHOLE = "sesam.roda.whole"

                # The env key holding the application instances whose
                # dispatch (#dispatch) runs, compared by identity.
                DISPATCHING = "sesam.roda.dispatching"

                # The env key holding the answer thrown to each
                # application instance (#thrown!).
                THROWN = "sesam.roda.thrown"

                # `app`'s answer once its dispatch (the block: Roda's,
                # which runs the after hooks) ran, made at the outermost
                # Gated alone (#outermost): a subclass configured again
                # holds Gated twice, and an after hook of its own, run
                # between them, is given the answer thrown, never the one
                # #whole makes of it.
                def self.dispatch(app, &)
                    outer = slot(app, DISPATCHING)
                    return yield if outer[app]
                    Once.again!(app, outer)
                    outer[app] = true
                    outermost(app, &)
                end

                # `app`'s answer whole (#whole), the one place the
                # request's writes reach an answer of the application's;
                # an exception raised past it takes them unwritten
                # (#unwritten!), so that no answer made in its place (a
                # 500 of a middleware rescuing it) sets the cookie of a
                # sign-in made before it, nor does Admitted write them.
                # It takes the mark of a front's refusal made before it
                # away (Refused.unfronted!), and raises the AnswerError of
                # a dispatch within that was one again (Once.raised!).
                def self.outermost(app, &)
                    Refused.unfronted!(app.env)
                    answer = whole(app, Once.raised!(app, answered(app, &)))
                ensure
                    dropped!(app, nil) unless answer
                    RodaPlugin.held(app)&.output&.ended!
                end

                # What `app`'s dispatch (the block) answers, a Refused
                # raised past the tree answered as sesam's refusal
                # (RodaPlugin.refused); sesam's own answer standing past
                # an exception an after hook raised on it which
                # error_handler left (its classes naming others, or none
                # loaded), logged (Handled.stood), as one it rescues is.
                def self.answered(app)
                    yield
                rescue Refused => e
                    dropped!(app, e)
                    RodaPlugin.refused(app, e)
                rescue StandardError, ScriptError => e
                    raise unless Handled.stands?(app, e)
                    Handled.stood(app, e)
                end

                # `answer`, one of sesam's to `app`'s request, kept as it
                # is (its headers and its body copied, each String of
                # them, #copied) for #whole: the after hooks Roda runs on
                # the answer thrown (error_handler's) change that one in
                # place, a cache policy over no-store among them, a
                # content-length or a cookie changed in place, or a body
                # its content-length no longer measures.
                def self.kept!(app, answer)
                    status, headers, body = answer
                    kept = slot(app, WHOLE)
                    copy = headers.dup.transform_values! { copied(it) }
                    kept[app] = [status, copy, copied(body)]
                    Refused.answered(app.env, kept[app]) if
                        Refused.answer?(app.env, answer)
                    thrown!(app, answer)
                end

                # `answer`, thrown to `app`'s after hooks, marked for
                # #released!.
                def self.thrown!(app, answer)
                    slot(app, THROWN)[app] = answer
                end

                # The Hash `app`'s env holds at `key`, one entry for each
                # application instance, compared by identity: no instance
                # variable of the application's.
                def self.slot(app, key)
                    app.env[key] ||= {}.compare_by_identity
                end

                # `value` (a header's value, or a Rack body of sesam's)
                # copied, each String and Array in it: a String frozen is
                # its own copy, and an empty Enumerator (#bodied) holds
                # none.
                def self.copied(value)
                    case value
                    when Array then value.map { copied(it) }
                    when String then value.frozen? ? value : value.dup
                    else value
                    end
                end

                # What `app` answers once every after hook ran (`answer`):
                # sesam's own answer whole (#kept!) where it made one, a
                # body an after hook put in its place closed (#released!),
                # what the request wrote past it (an after hook's sign-in,
                # that close's) taken unwritten;
                # else the application's, what its request's Api wrote
                # (in the tree or in an after hook) written over it
                # (#applied), so that no after hook undoes a write, and
                # one made in a late hook reaches the answer, as on
                # Sinatra past its filters; but for a refusal a front
                # within made (an application mounted behind a sesam of
                # its own: Refused.answer?), answered as it is, kept for
                # Admitted, none of the writes on it.
                def self.whole(app, answer)
                    kept = app.env[WHOLE]&.[](app)
                    if kept
                        released!(app)
                        unwritten!(app)
                        return kept
                    end
                    request = RodaPlugin.held(app) or return answer
                    inner = Refused.fronted(app.env, request)
                    return within(app, request, answer, inner) if inner
                    applied(answer, request.output)
                end

                # `inner`, a refusal a front within made (Refused.fronted:
                # as it made it, whatever a wrapper between made of
                # `answer`, whose body is closed), as #whole answers it.
                def self.within(app, request, answer, inner)
                    unwritten!(app)
                    request.output.closed!(answer[2])
                    Refused.answered(app.env, request.output.refusal!(inner))
                end

                # The answer thrown to `app`'s after hooks (#thrown!) not
                # answered: its body closed (Output#closed!: once, a close
                # refusing an AnswerError), which Rack would close were it
                # answered, the tree's own (a Rack::BodyProxy) or one an
                # after hook swapped in its place.
                def self.released!(app)
                    body = app.env[THROWN]&.delete(app)&.[](2)
                    RodaPlugin.request(app).output.closed!(body) if body
                end

                # No answer thrown to `app`'s after hooks answered: the one
                # `error` replaced (error_handler's, or a middleware's for
                # one raised past the dispatch: `error` nil) is not, nor a
                # refusal kept for Admitted (Output#refusal), its body
                # closed (#released!); and, `error` no
                # Refused, none of the request's writes either, taken
                # unwritten (Output#dropped!), so that a session signed in
                # before it sets no cookie on its 500. A Refused's are its
                # refusal's (RodaPlugin.refused).
                def self.dropped!(app, error)
                    app.env[WHOLE]&.delete(app)
                    RodaPlugin.held(app)&.output&.refusal
                    released!(app)
                ensure
                    unwritten!(app) unless error.is_a?(Refused)
                end

                # What `app`'s request wrote and no answer took yet taken
                # unwritten (Output#dropped!).
                def self.unwritten!(app)
                    RodaPlugin.held(app)&.output&.dropped!
                end

                # An answer of sesam's (`answer`, a Rack triplet) whose body
                # is no empty Array: status_handler and class_level_routing
                # take one for an answer not given, and replace it after the
                # tree, a HEAD's headers (no-store, WWW-Authenticate) and
                # status with it.
                def self.bodied(answer)
                    status, headers, body = answer
                    return answer unless body.is_a?(Array) && body.empty?
                    [status, headers, [].each]
                end

                # What `output` (Request#output) holds, written to `answer`
                # (the application's Rack triplet, Output#applied!): a status
                # over its own. A Set-Cookie Array of the tree's is copied
                # first, since a cookie is appended to it in place: one
                # frozen, or shared with another answer, is never changed.
                # An answer at a status Rack allows no entity header on
                # (1xx, 204, 304) is left none of them (#bare!).
                def self.applied(answer, output)
                    status, headers, body = answer
                    key = ::Rack::SET_COOKIE
                    cookies = headers[key]
                    headers[key] = cookies.dup if cookies.is_a?(Array)
                    status = output.applied!(headers) || status
                    [status, bare!(status, headers), body]
                end

                # `headers` with no Content-Type nor Content-Length at
                # `status` where Rack forbids them: a Content-Type an Api
                # wrote (r.sesam.answer) would make a 304 of the tree's or
                # an after hook's invalid.
                def self.bare!(status, headers)
                    return headers unless BARE[status.to_i]
                    headers.delete(::Rack::CONTENT_TYPE)
                    headers.delete(::Rack::CONTENT_LENGTH)
                    headers
                end

                # The statuses Rack allows no entity header on.
                BARE = ::Rack::Utils::STATUS_WITH_NO_ENTITY_BODY
            end

            # A request dispatched once by a class (Answers.dispatch).
            module Once
                # Nothing, where no instance of `app`'s class was
                # dispatched on its request before (`outer`, the
                # instances Answers.dispatch ran); AnswerError else, the
                # request's writes taken back: a class called from its
                # own route, or by a middleware again once it answered or
                # refused, would make a second answer of a request already
                # answered (Output#again!).
                def self.again!(app, outer)
                    return unless outer.each_key.any?(app.class)
                    output = Admitted.held(app.env, app.class)&.output
                    output&.dropped!
                    output&.refusal
                    raise outer[Once] = AnswerError.again(app.class)
                end

                # The AnswerError #again! raised for a dispatch within
                # `app`'s (a class call from its route, whose middleware
                # may have answered it), raised past the outer one too,
                # so that no answer of the request carries its writes;
                # `answer` (its own) else.
                def self.raised!(app, answer)
                    error = app.env[Answers::DISPATCHING][Once] or
                        return answer
                    raise error
                end
            end

            # The rack app of a class mounting middleware (`use`), which
            # Roda builds around the instance dispatch Gated wraps, so
            # that no middleware runs ungated: a request for one of
            # sesam's routes goes straight to the dispatch (`base`),
            # answered there as without middleware; any other is
            # admitted first (same_origin!, then admit!), a Refused
            # answered as sesam's refusal, then the middleware (`built`)
            # run, the Request kept for the class's instance (#held). It
            # writes none of the request's writes, which the dispatch
            # wrote (Answers.outermost); a refusal the dispatch answered
            # it answers as made, in place of what the middleware made of
            # it (Output#restored), so that no middleware's write (a
            # cache policy over no-store) reaches it.
            class Admitted
                # The env key holding the Requests admitted, each for
                # the class whose middleware it admitted.
                KEY = "sesam.roda.admitted"

                # The Request `klass`'s middleware was admitted by in
                # `env`, nil where none was.
                def self.held(env, klass) = env[KEY]&.[](klass)

                def initialize(klass, base, built)
                    @klass = klass
                    @base = base
                    @built = built
                end

                def call(env)
                    return @base.call(env) if sesams?(env)
                    Refused.unfronted!(env)
                    Refused.answers!(env)
                    request = RodaPlugin.endpoint(@klass)
                                        .request(::Rack::Request.new(env))
                    refused = refused(request)
                    return refused if refused
                    (env[KEY] ||= {}.compare_by_identity)[@klass] = request
                    request.output.restored(@built.call(env))
                end

                private

                # Whether `env` asks one of sesam's routes (Web.route).
                def sesams?(env)
                    Web.route(env["REQUEST_METHOD"], env["PATH_INFO"].to_s)
                end

                # `request` admitted, nil; its refusal answered else.
                def refused(request)
                    request.same_origin!
                    request.admit!
                    nil
                rescue Refused => e
                    request.refused(e)
                end
            end

            # The class's checks (RodaPlugin.checked!) when it is frozen,
            # and whenever its rack app is built, which every request to
            # a class not frozen asks first: a class not configured, a
            # subclass among them (its parent's Endpoint is not its own),
            # answers no request, before any code of its own (a before
            # hook of a plugin it loads, which precedes the Gated of its
            # parent's) can run. A class mounting middleware is served
            # through Admitted. A plugin :middleware loaded after sesam's
            # is refused there and then (RodaPlugin.unmiddled!): a Rack
            # `use` of the class, not frozen, makes Roda's subclass of it
            # without freezing it or building its rack app.
            module ClassMethods
                def freeze
                    RodaPlugin.checked!(self)
                    super
                end

                def plugin(...)
                    super
                    RodaPlugin.unmiddled!(self)
                end

                private

                # The rack app published once whole: Roda's own publishes
                # its middleware stack (@app) before Admitted could wrap
                # it, which a request to a class not frozen, asking it
                # meanwhile, would be served by ungated. The stack is built
                # here as Roda builds it (#stacked).
                def build_rack_app
                    RodaPlugin.checked!(self)
                    return super if @middleware.empty?
                    base = base_rack_app_callable(use_new_dispatch_api?)
                    @app = Admitted.new(self, base, stacked(base))
                end

                # `base` behind the class's middleware, the first used
                # outermost, each frozen where Roda freezes it.
                def stacked(base)
                    @middleware.reverse_each.reduce(base) do |inner, (args, bl)|
                        mid, *given = args
                        built = mid.new(inner, *given, &bl)
                        opts[:freeze_middleware] ? built.freeze : built
                    end
                end
            end

            # The tree's one method of sesam's.
            module RequestMethods
                # The request's Api (Request#api).
                def sesam = RodaPlugin.request(scope).api
            end

            # The main route behind sesam (RodaPlugin.gated): prepended
            # to the configured class, it runs before any plugin's own
            # _roda_run_main_route (Roda 3.111's hook around the tree; a
            # before hook is one), which are included. A subclass
            # configured again holds it twice, and is answered alike: its
            # request admitted once (Request#admit!), the inner answer
            # the outer one's, made whole by the outer alone
            # (Answers.dispatch). A Refused raised after the tree, by an
            # after hook or a class_level_routing route (both run by
            # error_handler, which the after hooks load), is answered as
            # sesam's refusal (RodaPlugin.refused) in place of
            # error_handler's own handling: no error_handler block of
            # the application's runs over it, as over one the tree
            # raised. Around error_handler's _roda_handle_main_route,
            # which runs the after hooks, sesam's answer reaches the
            # client as sesam made it, and the application's with what
            # its request wrote (Answers.whole); an exception raised
            # after it is answered in its place, none of those writes
            # with it. A Refused error_handler does not rescue (its
            # classes: naming others) is answered as sesam's refusal
            # there, never raised past the front; one an after hook
            # raises on error_handler's answer, as sesam's refusal in
            # its place (Handled).
            module Gated
                def _roda_handle_main_route
                    RodaPlugin::Answers.dispatch(self) { super }
                end

                def _roda_run_main_route(routed)
                    RodaPlugin.gated(self, routed) { super }
                end

                private

                def _handle_error(error)
                    RodaPlugin::Handled.answer(self, error) { super }
                end
            end

            # error_handler's handling of an exception as sesam takes part
            # in it (Gated#_handle_error): what the request wrote before it
            # taken unwritten, a Refused answered as sesam's refusal, any
            # other handled as Roda handles it (`super`: an _handle_error
            # of the application's, then error_handler's), the instance
            # Watched meanwhile. An after hook run on the answer that makes
            # which raises takes back what it wrote, Roda logging it and
            # answering that answer still; one that refuses is answered
            # as sesam's refusal in its place, unlogged.
            module Handled
                # The env key holding the application instances whose
                # error handling runs (#answer), each with the Refused an
                # after hook raised on its answer, nil before.
                HANDLING = "sesam.roda.handling"

                # `app`'s answer to `error`, the block's (Roda's handling)
                # but for a Refused, the error's or an after hook's
                # (#after), and for an exception an after hook raised on
                # sesam's own answer (#stood).
                def self.answer(app, error)
                    return stood(app, error) if stands?(app, error)
                    Answers.dropped!(app, error)
                    return RodaPlugin.refused(app, error) if
                        error.is_a?(Refused)
                    (handling = Answers.slot(app, HANDLING))[app] = nil
                    app.extend(Watched)
                    answer = yield
                    replaced(app, answer, handling.delete(app))
                ensure
                    handling&.delete(app)
                end

                # sesam's own answer to `app`'s request (Answers.kept!: a
                # refusal, the gate's, a route's of sesam's), on which an
                # after hook raised `error`: it stands, as Answers.whole
                # answers it, the error written to the env's rack.errors
                # for the server's log, no error_handler block of the
                # application's run over it.
                def self.stood(app, error)
                    app.env["rack.errors"]&.puts(
                        "sesam: #{error.class} (#{error.message}) raised " \
                        "by an after hook on sesam's answer, which stands"
                    )
                    app.env[Answers::WHOLE][app]
                end

                # Whether `error` is one #stood answers: no Refused, raised
                # once sesam made its answer to `app`'s request.
                def self.stands?(app, error)
                    !error.is_a?(Refused) && app.env[Answers::WHOLE]&.key?(app)
                end

                # `answer`, but for `late`, a Refused an after hook raised
                # on it: sesam's refusal in its place, its body closed.
                def self.replaced(app, answer, late)
                    return answer unless late
                    RodaPlugin.request(app).output.closed!(answer[2])
                    RodaPlugin.refused(app, late)
                end

                # `app`'s after hooks (the block) run on the answer
                # error_handler made (#answer), what they wrote taken back
                # should one raise; a Refused one raises kept for #answer,
                # not raised: Roda would log it, and answer that answer.
                def self.after(app)
                    mark = RodaPlugin.held(app)&.output&.pending
                    yield
                rescue Refused => e
                    app.env[HANDLING][app] = e
                    nil
                rescue StandardError
                    RodaPlugin.held(app)&.output&.undone!(mark)
                    raise
                end
            end

            # The after hooks of an instance whose exception error_handler
            # handles (Handled.answer extends it), as Handled.after runs
            # them: an instance's own, never a module of the class's,
            # which Roda's def_roda_after would alias over (alias_method
            # copies a prepended method into the class, which then calls
            # itself).
            module Watched
                private

                def _roda_after(answer)
                    Handled.after(self) { super }
                end
            end
        end
    end
end
