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

            # Where the Refused `app`'s request raised is kept (a
            # route's, a filter's: Refusing), in its env for its Request,
            # for its class's Mounted to answer by once Sinatra answered.
            FAILED = "sesam.sinatra.failed"

            # `boom`, a Refused raised in `app`'s request, kept for its
            # Request (#request: BindError for an instance reached past
            # its middleware, which no Mounted answers for).
            def self.failed!(app, boom)
                kept = request(app)
                failed = app.env[FAILED] ||= {}.compare_by_identity
                failed[kept] = boom
            end

            # What `app`'s request wrote before the exception Sinatra
            # handles now taken unwritten (Output#applied!), so that a
            # session signed in before it sets no cookie on the answer
            # its error block, or Sinatra, makes of it; what that block
            # writes is the answer's (Mounted#applied).
            def self.dropped!(app)
                kept(app)&.output&.applied!({})
            end

            # The block's value, what `app`'s request wrote in it taken
            # back unwritten (Output#undone!) if it raises anything, of
            # whatever class, but one of `spared`: a step of the
            # application's that failed (an error block, a filter)
            # writes nothing of the answer made past it, its 500 or the
            # one an error block answered.
            def self.undone!(app, spared = [])
                output = kept(app)&.output
                mark = output&.pending
                failed = true
                yield.tap { failed = false }
            rescue *spared
                failed = false
                raise
            ensure
                output&.undone!(mark) if failed
            end

            # sesam's Middleware as Sinatra mounts it: the Endpoint the
            # class it fronts is bound with (SinatraExtension.endpoint),
            # read at each request, so that binding again (bind)
            # publishes another, and a class never bound serves nothing
            # (BindError). A request for one of sesam's routes is the
            # Endpoint's; every other is admitted before the
            # application (#passed), as RackMiddleware::Gated admits.
            class Mounted < Middleware
                # The headers Rack forbids on an answer that has no body.
                ENTITY = [::Rack::CONTENT_TYPE, ::Rack::CONTENT_LENGTH].freeze

                # `klass`: the class it fronts (Mounting).
                def initialize(app, klass)
                    super(app, nil)
                    @klass = klass
                end

                private

                def endpoint = SinatraExtension.endpoint(@klass)

                # The application's request, admitted first: its Request
                # made by the Endpoint and kept in the env (Request::KEY)
                # for the class, compared by identity, so that another
                # class seeing the same env (Rack::Cascade) admits by its
                # own; the gate run (same_origin!, then admit!), then the
                # application called, and its answer finished (#answered)
                # once every filter of its ran. A Refused at the gate is
                # answered as sesam's refusal (#refused), and no filter,
                # route nor static file of the application's runs.
                def passed(env)
                    request = kept(env)
                    request.same_origin!
                    request.admit!
                    answered(env, request, super)
                rescue Refused => e
                    refused(env, request, e)
                end

                # The application's answer (`answer`, the Rack triplet
                # Sinatra built), finished here, on the way out, so that no
                # filter of the application's, run after sesam's write,
                # undoes it: a Refused its request raised (Refusing)
                # answered as sesam's refusal, in place of that answer
                # (its body closed, as Rack asks of whoever drops one);
                # else what its Output holds written over the answer
                # (#applied), an error block's writes among them (any
                # other exception took what was written before it:
                # Refusing). The Refused is taken, so that a Mounted
                # around this one (the class mounted twice) finishes
                # nothing twice.
                def answered(env, request, answer)
                    failed = env[FAILED]&.delete(request)
                    return applied(answer, request.output) unless failed
                    answer[2].close if answer[2].respond_to?(:close)
                    refused(env, request, failed)
                end

                # `failed` answered as sesam's refusal (Request#refusal),
                # whole (Output#answer: no-store with it).
                def refused(env, request, failed)
                    request.refusal(failed)
                    request.output.answer(head: env["REQUEST_METHOD"] == "HEAD")
                end

                # What `output` holds written to `answer` (Output#applied!),
                # a status over the answer's; at a status that has no
                # body (1xx, 204, 304: a 304 an etag of the application's
                # halted), none of the entity headers Rack forbids there,
                # which a write of the request's (its Content-Type) put
                # back over what Sinatra had taken off.
                def applied(answer, output)
                    code, headers, body = answer
                    code = output.applied!(headers) || code
                    if ::Rack::Utils::STATUS_WITH_NO_ENTITY_BODY.key?(code.to_i)
                        ENTITY.each { headers.delete(it) }
                    end
                    [code, headers, body]
                end

                # The Request kept for the class in `env`, made by its
                # Endpoint where none is (a class mounted twice on its
                # own, a subclass bound again, admits once).
                def kept(env)
                    kept = env[Request::KEY] ||= {}.compare_by_identity
                    kept[@klass] ||= endpoint.request(::Sinatra::Request.new(env))
                end
            end

            # The class's middleware as Sinatra builds it (#middleware:
            # its parent's, then its own), sesam's Mounted first, given
            # the class being built. First, so that a middleware the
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
                    [*mounted.map { [Mounted, [self]] }, *others]
                end
            end

            # The application's one helper of sesam's.
            module Helpers
                # The request's Api (Request#api).
                def sesam = SinatraExtension.request(self).api
            end

            # A Refused taken from Sinatra, which would handle it as the
            # exception it is: a server error to Sinatra (a Refused is no
            # Sinatra::Error), raised again under raise_errors and shown
            # as its exception page in development. Prepended to the
            # application's class (#registered), it overrides Sinatra's
            # handle_exception! (sinatra/base.rb, 4.2): a Refused it
            # keeps for Mounted (SinatraExtension.failed!) and marks as
            # Sinatra marks an error (sinatra.error: no error block of
            # the application's runs over it), and Mounted answers it as
            # sesam's refusal once every filter ran (Mounted#answered);
            # every other exception it leaves to Sinatra, its error
            # block's to answer, what the request wrote before it taken
            # first (SinatraExtension.dropped!), and what the block
            # wrote taken too should it raise. It overrides filter! as
            # well: a filter raising anything but a Refused takes back
            # what it wrote (SinatraExtension.undone!), Sinatra ignoring
            # an after filter's exception once an error block answered.
            module Refusing
                private

                def handle_exception!(boom)
                    unless boom.is_a?(Refused)
                        SinatraExtension.dropped!(self)
                        return SinatraExtension.undone!(self) { super }
                    end
                    SinatraExtension.failed!(self, boom)
                    @env["sinatra.error"] = boom
                    []
                end

                def filter!(...)
                    SinatraExtension.undone!(self, [Refused]) { super }
                end
            end
        end
    end
end
