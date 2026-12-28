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
            # method left on it. It returns `app` itself; bound again it
            # is checked anew, its Endpoint taken away first, then the
            # arguments taken (#made), so that an application failing its
            # checks again, or bound with what bind does not take (an
            # ArgumentError), is served no longer, not left serving under
            # the Endpoint it held before.
            def self.bind(app, **given)
                registered!(app)
                app.instance_variable_set(MARK, nil)
                endpoint = made(**given)
                helper!(app)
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

            # Where the exception `app`'s request raised is kept (a
            # route's, a filter's: Refusing), in its env for its Request,
            # for its class's Mounted to answer by once Sinatra answered.
            FAILED = "sesam.sinatra.failed"

            # `boom`, raised in `app`'s request, kept for its Request
            # (#kept): none for an instance reached past its middleware,
            # which no Mounted answers for.
            def self.failed!(app, boom)
                kept = kept(app)
                return unless kept
                failed = app.env[FAILED] ||= {}.compare_by_identity
                failed[kept] = boom
            end

            # sesam's Middleware as Sinatra mounts it: the Endpoint the
            # class it fronts is bound with (SinatraExtension.endpoint),
            # read at each request, so that binding again (bind)
            # publishes another, and a class never bound serves nothing
            # (BindError). A request for one of sesam's routes is the
            # Endpoint's; every other is admitted before the
            # application (#passed), as RackMiddleware::Gated admits.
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
                # any other exception answered as Sinatra answered it,
                # none of the request's writes with it (#dropped), as no
                # other front applies them past an exception; else what
                # its Output holds written over the answer (#applied).
                # The exception is taken, so that a Mounted around this
                # one (the class mounted twice) finishes nothing twice.
                def answered(env, request, answer)
                    failed = env[FAILED]&.delete(request)
                    case failed
                    when nil then applied(answer, request.output)
                    when Refused
                        answer[2].close if answer[2].respond_to?(:close)
                        refused(env, request, failed)
                    else dropped(answer, request.output)
                    end
                end

                # `failed` answered as sesam's refusal (Request#refusal),
                # whole (Output#answer: no-store with it).
                def refused(env, request, failed)
                    request.refusal(failed)
                    request.output.answer(head: env["REQUEST_METHOD"] == "HEAD")
                end

                # What `output` holds written to `answer` (Output#applied!),
                # a status over the answer's.
                def applied(answer, output)
                    code, headers, body = answer
                    [output.applied!(headers) || code, headers, body]
                end

                # `answer` as it is, what `output` holds taken unwritten,
                # so that a Mounted around this one writes none of it: a
                # session signed in before the exception sets no cookie on
                # its 500.
                def dropped(answer, output)
                    output.applied!({})
                    answer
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
            # its parent's, then its own), sesam's Mounted given the
            # class being built: a subclass inherits its parent's
            # entries, the class they were used on with them, and would
            # else be served by its parent's Endpoint, not its own.
            module Mounting
                def middleware
                    super.map do |entry|
                        entry.first.equal?(Mounted) ? [Mounted, [self]] : entry
                    end
                end
            end

            # The application's one helper of sesam's.
            module Helpers
                # The request's Api (Request#api).
                def sesam = SinatraExtension.request(self).api
            end

            # Every exception of the request's kept for Mounted
            # (SinatraExtension.failed!), and a Refused taken from
            # Sinatra, which would handle it as the exception it is: a
            # server error to Sinatra (a Refused is no Sinatra::Error),
            # raised again under raise_errors and shown as its exception
            # page in development. Prepended to the application's class
            # (#registered), it overrides Sinatra's handle_exception!
            # (sinatra/base.rb, 4.2): a Refused it marks as Sinatra marks
            # an error (sinatra.error: no error block of the
            # application's runs over it), and Mounted answers it as
            # sesam's refusal once every filter ran (Mounted#answered);
            # every other exception it leaves to Sinatra.
            module Refusing
                private

                def handle_exception!(boom)
                    SinatraExtension.failed!(self, boom)
                    return super unless boom.is_a?(Refused)
                    SinatraExtension.request(self)
                    @env["sinatra.error"] = boom
                    []
                end
            end
        end
    end
end
