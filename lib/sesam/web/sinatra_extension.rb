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
        # and reaches no filter nor route of the application's. The
        # application reaches the request's Api as `sesam`, its one
        # helper, and gates its own routes in a before filter:
        # `sesam.same_origin!` then `sesam.admit! unless sesam.open?`.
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
                written(app)
                app.use Mounted, app
            end

            # `app`, a class of Sinatra::Base's registering this
            # extension, served by the Endpoint made of `settings`,
            # `hooks` and `replies` (Endpoint.new: BindError naming the
            # first failure): its helper `sesam` its own, no sesam_*
            # method left on it. It returns `app` itself; bound again it
            # is checked anew, its Endpoint taken away first, so that an
            # application failing its checks again is served no longer,
            # not left serving under the Endpoint it held before.
            def self.bind(app, settings:, hooks: Hooks.new,
                          replies: Replies.new)
                registered!(app)
                app.instance_variable_set(MARK, nil)
                endpoint = Endpoint.new(settings:, hooks:, replies:)
                helper!(app)
                app.instance_variable_set(MARK, endpoint)
                app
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

            # The Request of `app`'s current request, made at its first
            # call by its class's Endpoint and kept in the env (Request::KEY)
            # for `app` alone, the instance compared by identity.
            def self.request(app)
                endpoint = endpoint(app.settings)
                kept = app.request.env[Request::KEY] ||= {}.compare_by_identity
                kept[app] ||= endpoint.request(app.request)
            end

            # The Request of `app`'s current request where one was made
            # (#request), nil else: none is made here.
            def self.kept(app) = app.request.env[Request::KEY]&.[](app)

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

            # What a request wrote of its answer and was not written yet
            # (the application's own route calling its Api), written to
            # `app`'s response after every route (#applied!).
            def self.written(app)
                app.after do
                    kept = SinatraExtension.kept(self)
                    SinatraExtension.applied!(self, kept.output) if kept
                end
            end

            # What `output` (Request#output) holds, written to `app`'s
            # response (Sinatra's) in the order it was written, and taken
            # from it (Output#taken!): after the application's own route,
            # for what a call it made of its Api wrote, or a transaction
            # committed after the answer. Its
            # status but after an error of the application's
            # (sinatra.error, a Refused but), whose status Sinatra set
            # over it.
            def self.applied!(app, output)
                errored = app.env["sinatra.error"]
                failed = errored && !errored.is_a?(Refused)
                output.taken!.each do |kind, *args|
                    case kind
                    when :status then app.status(*args) unless failed
                    when :headers then app.headers(*args)
                    when :cookie then app.response.set_cookie(*args)
                    else raise ArgumentError, "sesam: #{kind} is no write"
                    end
                end
            end

            # sesam's Middleware as Sinatra mounts it: the Endpoint the
            # class it fronts is bound with (SinatraExtension.endpoint),
            # read at each request for one of sesam's routes, so that
            # binding again (bind) publishes another, and a class never
            # bound serves no route of sesam's (BindError).
            class Mounted < Middleware
                # `klass`: the class it fronts (Mounting).
                def initialize(app, klass)
                    super(app, nil)
                    @klass = klass
                end

                private

                def endpoint = SinatraExtension.endpoint(@klass)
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

            # A Refused answered as sesam's refusal (Request#refusal),
            # before Sinatra handles it as the exception it is: a server
            # error to Sinatra (a Refused is no Sinatra::Error), raised
            # again under raise_errors and shown as its exception page in
            # development. Prepended to the application's class
            # (#registered), it overrides Sinatra's handle_exception!
            # (sinatra/base.rb, 4.2) for a Refused alone, which it marks
            # as Sinatra marks an error (sinatra.error: no error block of
            # the application's runs over it), and leaves every other
            # exception to Sinatra.
            module Refusing
                private

                def handle_exception!(boom)
                    return super unless boom.is_a?(Refused)
                    @env["sinatra.error"] = boom
                    request = SinatraExtension.request(self)
                    request.refusal(boom)
                    SinatraExtension.applied!(self, request.output)
                    request.output.body
                end
            end
        end
    end
end
