# frozen_string_literal: true

begin
    require "sinatra/base"
rescue LoadError
    raise LoadError, "sesam/web/sinatra_extension needs the sinatra gem: " \
                     "add it to the application's Gemfile"
end

require "sesam/web"

module Sesam
    module Web
        # sesam's front for Sinatra: `register Sesam::Web::SinatraExtension`
        # in the application, which mounts sesam's routes in front of it
        # (Mounted, Rack middleware of Sinatra's `use`), and `run
        # Sesam::Web::SinatraExtension.bind(App, settings:, hooks:,
        # replies:)` as config.ru's last line, which makes the Endpoint
        # (the whole check of the Settings, the hooks and the renderer),
        # checks the class, and publishes the Endpoint on it. A request
        # for one of sesam's routes is the Endpoint's to answer
        # (Endpoint#call: the gate, the route, its refusal, no-store),
        # and reaches no filter nor route of the application's; every
        # other request is admitted there first (same_origin!, then
        # admit!), before any filter, route or static file of the
        # application's, so that no route of it can forget the gate. A
        # page that must answer a caller not signed in (a recovery
        # link's landing page) is no route of this class's: it is
        # another application, mounted beside it in config.ru, which
        # sesam does not gate:
        #
        #   map("/welcome") { run WelcomePage }
        #   run Sesam::Web::SinatraExtension.bind(App, settings:)
        #
        # The application reaches the request's Api as `sesam`, its one
        # helper.
        module SinatraExtension
            # The class's instance variable holding its Endpoint: an
            # instance variable of the class alone, so that a subclass,
            # which inherits Sinatra's settings, is not served by its
            # parent's.
            MARK = :@sesam_endpoint

            def self.registered(app)
                app.helpers Helpers
                app.prepend Refusing
                app.extend Mounting
                app.use Mounted, app
            end

            # `app`, a class of Sinatra::Base's registering this
            # extension, served by the Endpoint made of `settings`,
            # `hooks` and `replies` (Endpoint.new: BindError naming the
            # first failure): its helper `sesam` its own, no sesam_*
            # method nor setting of sesam's left on it. It returns `app`
            # itself; bound again it is checked anew, its Endpoint taken
            # away first, then the arguments taken (#made), so that an
            # application failing its checks again, or bound with what
            # bind does not take (an ArgumentError), is served no longer,
            # not left serving under the Endpoint it held before.
            def self.bind(app, **given)
                registered!(app)
                app.instance_variable_set(MARK, nil)
                endpoint = made(**given)
                helper!(app)
                settings!(app)
                app.instance_variable_set(MARK, endpoint)
                app
            end

            # The Endpoint bind makes, of what it takes.
            def self.made(settings:, hooks: Hooks.new, replies: Replies.new)
                Endpoint.new(settings:, hooks:, replies:)
            end

            # The Endpoint `klass` (a request's application class) is
            # bound with; BindError naming it else: an application run
            # without its checks serves no route nor helper of sesam's.
            def self.endpoint(klass)
                endpoint = klass.instance_variable_get(MARK)
                return endpoint if endpoint
                raise BindError, "sesam: #{klass} is not bound: config.ru " \
                                 "runs Sesam::Web::SinatraExtension" \
                                 ".bind(#{klass}, settings: ...)"
            end

            # The Request of `app`'s current request, the one its class's
            # Mounted made and admitted (Mounted#passed); BindError else
            # (a class never bound, or an instance reached past its
            # middleware: Sinatra's new!), so that no route of the
            # application's is served a Request its gate never ran on.
            def self.request(app)
                klass = app.settings
                endpoint(klass)
                kept = kept(app)
                return kept if kept
                raise BindError, "sesam: #{klass} was called past its " \
                                 "middleware, which admits each request"
            end

            # The Request of `app`'s current request where its class's
            # Mounted made one (#request), nil else.
            def self.kept(app)
                app.request.env[Request::KEY]&.[](app.settings)
            end

            # A class of Sinatra::Base's registering this extension: an
            # instance (App.new), a module or another Rack application
            # has no helpers to check.
            def self.registered!(app)
                unless app.is_a?(Class) && app < ::Sinatra::Base
                    raise BindError, "sesam: bind takes a Sinatra::Base " \
                                     "subclass, not #{app.inspect}"
                end
                return if app.extensions.include?(SinatraExtension)
                raise BindError, "sesam: #{app} does not register " \
                                 "Sesam::Web::SinatraExtension"
            end

            # The helper `sesam` sesam's own (Helpers), never shadowed by
            # one of the application's, and no method named sesam_*,
            # public or private: a helper of another sesam's, which no
            # longer exists, or a hook written as a method of the
            # application's, which sesam never calls (Hooks).
            def self.helper!(app)
                unless app.instance_method(:sesam).owner.equal?(Helpers)
                    raise BindError, "sesam: #{app} defines its own sesam, " \
                                     "the helper sesam's Api is reached by"
                end
                names = app.instance_methods + app.private_instance_methods
                left = names.grep(/\Asesam_/)
                return if left.empty?
                raise BindError, "sesam: #{left.sort.join(", ")}: no method " \
                                 "of the application's is sesam's; hooks " \
                                 "are a Sesam::Web::Hooks (bind's hooks:)"
            end

            # The Sinatra settings no sesam reads, each with what bind
            # takes in its place.
            SETTINGS = { sesam: "settings:", sesam_replies: "replies:" }.freeze

            # No setting of `app`'s (its own or its parent's) among
            # SETTINGS: a renderer, or Settings, set there would be
            # silently replaced by what bind is given.
            def self.settings!(app)
                name, taken = SETTINGS.find { app.respond_to?(it.first) }
                return unless name
                raise BindError, "sesam: #{app} has set :#{name}, which no " \
                                 "sesam reads: Sesam::Web::SinatraExtension" \
                                 ".bind takes it as bind's #{taken}"
            end

            # The instance's dispatch as sesam takes part in it
            # (Refusing): where the request's writes reach the answer,
            # where a Refused raised anywhere in it is answered, and where
            # a step of the application's that failed takes back what it
            # wrote.
            module Dispatch
                # Where the Refused an instance's dispatch raised is kept (a
                # route's, a filter's: Refusing), in the env it was
                # dispatched (a middleware's copy among them), for the
                # instance, compared by identity, for its dispatch to answer
                # by once Sinatra answered (#dispatched).
                FAILED = "sesam.sinatra.failed"

                # Where the NotFound Sinatra raises itself for a request no
                # route answers (Refusing#route_missing: a pass to none,
                # a path none matches) is kept, for the instance, compared
                # by identity: no exception of the application's, but
                # Sinatra's normal end, its writes kept (#dropped!).
                MISSING = "sesam.sinatra.missing"

                # The headers Rack forbids on an answer that has no body.
                ENTITY = [::Rack::CONTENT_TYPE, ::Rack::CONTENT_LENGTH].freeze

                # `app`'s dispatch of `env` (an instance's: Sinatra's call!,
                # the block, Refusing#call!), the one place its request's
                # writes reach an answer: on a normal end (a return, a halt,
                # a redirect, a pass), every one of them on the answer that
                # leaves it (#answered), or sesam's refusal in its place;
                # on any exception leaving it, none (Output#dropped!),
                # whatever a middleware or the server makes of it. A Refused
                # Sinatra leaves to it (a status error block's, an error
                # block's: Sinatra's call! runs them past handle_exception!)
                # is answered as sesam's refusal. The Request reads the env
                # dispatched (Request#reach!: a middleware's copy). It is
                # the request's one dispatch (Dispatched#instance!): another
                # (a route's call(env)) is AnswerError before it runs, and
                # raised again as this one ends (Dispatched#raised!); the
                # same instance's, nested in it (a class registering sesam
                # over a parent that did holds Refusing twice, its own
                # call! between them), is this one, run as it is. An
                # instance reached past its class's Mounted has no Request
                # (Helpers refuses it).
                def self.dispatched(app, env, &)
                    request = kept(env, app) or return yield
                    record = Dispatched.of(env)
                    return yield if record.nested?(app)
                    record.instance!(app)
                    request.reach!(env)
                    ended(app, request, record, &)
                end

                # The dispatch (the block) run, its answer (#answered), or
                # sesam's refusal for a Refused Sinatra leaves to it, the
                # body it held closed (Output#closed!); the writes it made
                # taken back unless one is made, and its request ended
                # (Output#ended!).
                def self.ended(app, request, record)
                    answer = nil
                    answer = answered(app, request, yield, record)
                rescue Refused => e
                    answer = failed(app, request, record, e)
                ensure
                    request.output.dropped! unless answer
                    request.output.ended!
                end

                # sesam's refusal for `boom`, a Refused Sinatra left to
                # the dispatch (a step's, or the application's own call!
                # past Sinatra's), the body it held closed; the
                # AnswerError of a dispatch again from within it raised.
                # A Refused a body's close raises as Sinatra finishes a
                # 204's or a 304's answer is none: that close is sesam's
                # (#closing!), its AnswerError raised there.
                def self.failed(app, request, record, boom)
                    record.raised!
                    released!(app, request)
                    request.output.closed!(app.response.body)
                    refused(request, boom)
                end

                # The Refused kept for `app` (FAILED: the last raised in
                # its dispatch), nil for none, taken, every body a
                # refusal displaced closed (Output#closed!: once each).
                def self.released!(app, request)
                    failed, held = app.env[FAILED]&.delete(app)
                    held&.each { request.output.closed!(it) }
                    failed
                end

                # `app`'s response closing its body through sesam's
                # (Output#closed!), as Sinatra closes it finishing a 204's
                # or a 304's answer: once, whoever closes it first, a
                # Refused that close raises an AnswerError there.
                def self.closing!(app)
                    output = SinatraExtension.kept(app)&.output or return
                    app.response.define_singleton_method(:close) do
                        output.closed!(body)
                    end
                end

                # The Request `app`'s class's Mounted made for `env`, nil
                # where none did.
                def self.kept(env, app) = env[Request::KEY]&.[](app.settings)

                # `answer`, the Rack triplet Sinatra made: a Refused the
                # dispatch raised (Refusing: FAILED) answered as sesam's
                # refusal in its place, its body closed (Output#closed!:
                # once, a close refusing an AnswerError); else what the
                # request's Output holds written over it (#applied). The
                # AnswerError of a dispatch again from within it is raised
                # first (Dispatched#raised!), `answer`'s body closed.
                def self.answered(app, request, answer, record)
                    failed = released!(app, request)
                    raised!(record, request, answer)
                    return applied(answer, request.output) unless failed
                    request.output.closed!(answer[2])
                    refused(request, failed)
                end

                # Nothing, where `record` holds no dispatch again
                # (Dispatched#raised!); its AnswerError else, `answer`'s
                # body closed first.
                def self.raised!(record, request, answer)
                    record.raised!
                rescue AnswerError
                    request.output.closed!(answer[2])
                    raise
                end

                # `failed` answered as sesam's refusal (Request#refused),
                # the dispatch's writes taken back (Output#dropped!), kept
                # for Mounted to answer as made (Output#refusal!).
                def self.refused(request, failed)
                    request.output.dropped!
                    request.output.refusal!(request.refused(failed))
                end

                # What `output` holds written to `answer` (Output#applied!),
                # a status over the answer's; at a status that has no body
                # (1xx, 204, 304: a 304 an etag of the application's
                # halted), none of the entity headers Rack forbids there,
                # which a write of the request's (its Content-Type) put back
                # over what Sinatra had taken off.
                def self.applied(answer, output)
                    code, headers, body = answer
                    code = output.applied!(headers) || code
                    if ::Rack::Utils::STATUS_WITH_NO_ENTITY_BODY.key?(code.to_i)
                        ENTITY.each { headers.delete(it) }
                    end
                    [code, headers, body]
                end

                # `boom`, a Refused raised in `app`'s dispatch, kept for it
                # (FAILED; SinatraExtension.request: BindError for an
                # instance reached past its middleware), and marked as
                # Sinatra marks an error (sinatra.error: no error block of
                # the application's runs over it): Sinatra answers an empty
                # body for it. The body it held is kept with it, after
                # those an earlier refusal displaced (a route's refusal,
                # then an after filter's), each closed by the dispatch
                # (#released!), as Rack asks of whoever drops one: out of
                # Sinatra's dispatch!, which would swallow the AnswerError
                # of a close refusing there.
                def self.failed!(app, boom)
                    SinatraExtension.request(app)
                    failed = app.env[FAILED] ||= {}.compare_by_identity
                    held = failed[app]&.last || []
                    failed[app] = [boom, [*held, app.response.body]]
                    app.env["sinatra.error"] = boom
                    []
                end

                # What `app`'s request wrote in its dispatch before the
                # exception Sinatra handles now taken unwritten
                # (Output#dropped!): the answer it was written for is
                # replaced, by the one its error block, or Sinatra, makes
                # of the exception, which is what that block writes. The
                # NotFound kept (MISSING) is read, not taken: a class
                # registering sesam over a parent that did handles it
                # once for each.
                def self.dropped!(app, boom)
                    return if app.env[MISSING]&.[](app).equal?(boom)
                    SinatraExtension.kept(app)&.output&.dropped!
                end

                # `missing`, the NotFound `app`'s route_missing raised for
                # its request no route answers, kept (MISSING) for
                # #dropped! where it is Sinatra's own: one an
                # application's route_missing raises is the application's.
                def self.missing!(app, missing)
                    return unless sinatra_s?(app.method(:route_missing))
                    (app.env[MISSING] ||= {}.compare_by_identity)[app] = missing
                end

                # Whether `method` (Refusing#route_missing) reaches
                # Sinatra's own past every Refusing.
                def self.sinatra_s?(meth)
                    meth = meth.super_method while meth.owner.equal?(Refusing)
                    meth.owner.equal?(::Sinatra::Base)
                end

                # The block's value (a filter's, Refusing#filter!), what
                # `app`'s request wrote in it taken back unwritten
                # (Output#undone!) if it raises: a filter that failed writes
                # nothing of the answer made past it, even one Sinatra
                # answers still (an after filter's exception once an error
                # block answered, which it ignores). A halt is a normal end,
                # which keeps them. A Refused raised once an error block
                # answered, which Sinatra ignores too, is kept (#failed!), so
                # that the dispatch answers it.
                def self.filtered(app, &)
                    output = SinatraExtension.kept(app)&.output
                    mark = output&.mark
                    ended = false
                    halting(-> { ended = true }, &)
                rescue Refused => e
                    failed!(app, e) if app.env["sinatra.error"]
                    raise
                ensure
                    output&.undone!(mark) unless ended
                end

                # The block's value, `ended` called once it returned, or
                # threw a halt (Sinatra's normal end), thrown on.
                def self.halting(ended)
                    halted = catch(:halt) { return yield.tap { ended.call } }
                    ended.call
                    throw :halt, halted
                end
            end

            # sesam's Middleware as Sinatra mounts it: the Endpoint the
            # class it fronts is bound with (SinatraExtension.endpoint),
            # read at each request, so that binding again (bind)
            # publishes another, and a class never bound serves nothing
            # (BindError). A request for one of sesam's routes is the
            # Endpoint's; every other is admitted before the
            # application (#passed), as RackMiddleware::Gated admits.
            # It writes none of the request's writes: the instance's
            # dispatch does (Dispatch.dispatched).
            class Mounted < Middleware
                # `klass`: the class it fronts (Mounting).
                def initialize(app, klass)
                    super(app, nil)
                    @klass = klass
                end

                private

                def endpoint = SinatraExtension.endpoint(@klass)

                # The application's request, admitted first: its Request
                # made by the Endpoint and kept in the env (Request::KEY)
                # for the class, compared by identity; the gate run
                # (same_origin!, then admit!), then the application
                # called, its request ended with the call (Output#ended!:
                # an Api a gate's renderer kept). A Refused at the gate is
                # answered as sesam's refusal (Request#refused), and no
                # filter, route nor
                # static file of the application's runs; one the
                # dispatch answered is answered as it made it, in place of
                # what the class's middleware made of it (Output#restored),
                # so that no middleware's write (a cache policy over
                # no-store) changes it.
                def passed(env)
                    request = kept(env)
                    request.same_origin!
                    request.admit!
                    request.output.restored(super)
                rescue Refused => e
                    request.refused(e)
                ensure
                    request&.output&.ended!
                end

                # The Request kept for the class in `env`, made by its
                # Endpoint, joined to the request's dispatch (Dispatched
                # #joined).
                def kept(env)
                    kept = env[Request::KEY] ||= {}.compare_by_identity
                    made = endpoint.request(::Sinatra::Request.new(env))
                    kept[@klass] = Dispatched.of(env).joined(made)
                end

                def dispatching = @klass
            end

            # The class's middleware as Sinatra builds it (#middleware:
            # its parent's, then its own), sesam's Mounted first, once,
            # given the class being built: a class registering sesam
            # over a parent that did takes the request in once. First,
            # so that a middleware the
            # class used before registering this extension, or inherited
            # from a parent class, runs behind the gate, not in front of
            # it, ungated; Sinatra's own (Rack::Protection, its
            # exception page...) stays outside, built before any of
            # these (Sinatra::Base.build). Given the class, since a
            # subclass inherits its parent's entries, the class they were
            # used on with them, and would else be served by its
            # parent's Endpoint, not its own.
            module Mounting
                def middleware
                    mounted, others = super.partition do |entry|
                        entry.first.equal?(Mounted)
                    end
                    mounted.empty? ? others : [[Mounted, [self]], *others]
                end
            end

            # The application's one helper of sesam's.
            module Helpers
                # The request's Api (Request#api).
                def sesam = SinatraExtension.request(self).api
            end

            # The instance's dispatch, and a Refused taken from Sinatra,
            # which would handle it as the exception it is: a server
            # error to Sinatra (a Refused is no Sinatra::Error), raised
            # again under raise_errors and shown as its exception page
            # in development. Prepended to the application's class
            # (#registered), it overrides Sinatra's call!, the
            # instance's dispatch, where the request's writes reach the
            # answer, or are dropped with an exception leaving it
            # (Dispatch.dispatched); and handle_exception!
            # (sinatra/base.rb, 4.2): a Refused it keeps for that
            # dispatch to answer as sesam's refusal
            # (Dispatch.failed!); every other exception it leaves
            # to Sinatra, its error block's to answer, what the request
            # wrote before it taken first (Dispatch.dropped!), a Refused
            # that block raises kept as well, before the after filters
            # run (a halt of theirs would else replace it), but for
            # the NotFound Sinatra raises itself for a request no route
            # answers, which is its normal end (route_missing).
            # It overrides filter! as well: a filter raising takes back
            # what it wrote, and a Refused an after filter raises once an
            # error block answered, which Sinatra ignores, is kept for
            # the dispatch (Dispatch.filtered); and dispatch!, which
            # has the response close its body through sesam's, so that
            # the close of a body Sinatra discards as it finishes the
            # answer is closed once, a Refused it raises an AnswerError
            # (Dispatch.closing!), defined once a response: a class
            # registering sesam over a parent that did dispatches it
            # twice.
            module Refusing
                def call!(env)
                    Dispatch.dispatched(self, env) { super }
                end

                private

                def handle_exception!(boom)
                    return Dispatch.failed!(self, boom) if boom.is_a?(Refused)
                    Dispatch.dropped!(self, boom)
                    super
                rescue Refused => e
                    Dispatch.failed!(self, e)
                end

                def route_missing
                    super
                rescue ::Sinatra::NotFound => e
                    Dispatch.missing!(self, e)
                    raise
                end

                def filter!(...)
                    Dispatch.filtered(self) { super }
                end

                def dispatch!
                    closing = response.singleton_methods(false)
                    Dispatch.closing!(self) unless closing.include?(:close)
                    super
                end
            end
        end
    end
end
