# frozen_string_literal: true

begin
    require "sinatra/base"
rescue LoadError
    raise LoadError, "sesam/web needs the sinatra gem: add it to the " \
                     "application's Gemfile"
end

require "sesam"
require "sesam/web/replies"
require "sesam/web/body"
require "sesam/web/caller_rules"
require "sesam/web/gone"
require "sesam/web/holding"
require "sesam/web/signing"
require "sesam/web/output"
require "sesam/web/request"
require "sesam/web/detached"
require "sesam/web/api"
require "sesam/web/bind"
require "sesam/web/part"
require "sesam/web/change"
require "sesam/web/gate"
require "sesam/web/throttle_keys"
require "sesam/web/limits"
require "sesam/web/carried_proof"
require "sesam/web/ceremony"
require "sesam/web/confirm_asked"
require "sesam/web/confirm_spend"
require "sesam/web/confirm"
require "sesam/web/password_proof"
require "sesam/web/session_routes"
require "sesam/web/passkey_proof"
require "sesam/web/passkey_sign_in"
require "sesam/web/passkey_routes"
require "sesam/web/pending"
require "sesam/web/second_routes"
require "sesam/web/totp_routes"
require "sesam/web/code_routes"
require "sesam/web/invite_second"
require "sesam/web/invited_passkey"
require "sesam/web/invite_key"
require "sesam/web/invite_routes"
require "sesam/web/recovery_routes"
require "sesam/web/link_routes"
require "sesam/web/no_store"

module Sesam
    # The sign-in routes and the gate's helpers, as a Sinatra extension:
    # `register Sesam::Web` in the application, `set :sesam,` its
    # Settings, and, for its own routes, `sesam_same_origin!` then
    # `sesam_admit! unless sesam_open?` in a before filter: sesam's
    # routes run both themselves (Request#run), each once a request.
    # Every helper it adds is named sesam_*. config.ru runs the
    # application through Web.bind, which checks it once its helpers
    # are all defined: sesam serves no application it did not check.
    #
    # How answers and refusals render is declared, never guessed from
    # a name: `set :sesam_replies,` a module defining `answer` and
    # `refusal` (what a Refused answers: a refusal is always sesam's
    # own Refused, raised, so that it rolls back the transaction it
    # crosses), else Replies. What the application may define, else
    # sesam's default is used (Hooks), are the hooks
    # `sesam_changed(change, store)` (in the transaction where a user
    # changed their way in, handed the Web::Change), `sesam_notify(name,
    # kind, **data)` (after it, or after a one-shot link spent: one of
    # Web::Change::KINDS; the application's own kind given to
    # sesam_confirm!'s block or sesam_spend!'s kind:, with what it
    # told by sesam_tell) and
    # `sesam_profile(name)` (a Hash merged into what GET /session and
    # an invitation's check answer). A method the
    # application already has is never replaced, whichever comes first.
    # What it calls of sesam is Api's, which it may not define itself
    # (#clashes!): sesam's routes call the request's Request directly.
    module Web
        # The route sets, each a Part answering its ROUTES.
        SETS = [SessionRoutes, PasskeyRoutes, SecondRoutes, TotpRoutes,
                CodeRoutes, InviteRoutes, RecoveryRoutes, LinkRoutes].freeze

        def self.registered(app)
            app.set :sesam, nil unless app.respond_to?(:sesam)
            app.set :sesam_replies, Replies unless
                app.respond_to?(:sesam_replies)
            app.helpers missing(app, Hooks)
            clashes!(app)
            app.helpers Api
            routes(app)
        end

        # sesam's routes on `app`, its refusals rendered, what a request
        # wrote of its answer written to the response (#written), and
        # every answer of sesam's kept by no cache (NoStore).
        def self.routes(app)
            app.error(Refused) do
                request = Request.of(self)
                request.refusal(env["sinatra.error"])
                request.output.body
            end
            written(app)
            SETS.each { draw(app, it) }
            app.use NoStore, app
        end

        # What a request wrote of its answer and was not written yet,
        # written to `app`'s response after every route, the
        # application's own too (#applied!).
        def self.written(app)
            app.after do
                kept = Request.kept(self)
                Web.applied!(self, kept.output) if kept
            end
        end

        # `app`, its helpers all defined, checked and marked as served
        # (Bind): what config.ru runs, `run Sesam::Web.bind(App)`. It
        # returns `app` itself, adding nothing to it; bound again, with
        # the same Settings or new ones, it checks it anew. A request of
        # an application not bound with the Settings it holds now fails
        # (Request.of). Served with recovery off, it withdraws every
        # recovery link mailed while it was on (Users#recovery_closed!):
        # an application turning it off over a leak must not leave
        # them to open again once it is turned back on.
        def self.bind(app)
            bound = Bind.new(app).bind!
            settings = bound.sesam
            settings.with_users(&:recovery_closed!) unless settings.recovery
            bound
        end

        # Whether `verb` and `path` are one of sesam's routes open to all
        # (Route#open): signing in is what a browser with no session
        # does, and one whose session lapsed must still be able to drop
        # it.
        def self.open?(verb, path)
            SETS.any? do |set|
                set::ROUTES.any? do |route|
                    route.open && route.path == path &&
                        route.verb.to_s.upcase == verb
                end
            end
        end

        # The routes of `set` (a Part's ROUTES) on `app`, each answered
        # by the request's `set` (Request#run), with the body its Output
        # holds then.
        def self.draw(app, set)
            set::ROUTES.each do |route|
                app.public_send(route.verb, route.path) do
                    request = Request.of(self)
                    request.run(set, route.action, open: route.open)
                    request.output.body
                end
            end
        end

        # What `output` (Request#output) holds, written to `app`'s
        # response (Sinatra's) in the order it was written, and taken
        # from it (Output#taken!): before a render (Request#render), so
        # that the renderer, run as the application, writes over it, and
        # after the route, for what a helper the application's own route
        # called wrote, or a transaction committed after the render. Its
        # status but after an error (sinatra.error), whose status Sinatra
        # set over it.
        def self.applied!(app, output)
            errored = app.env["sinatra.error"]
            output.taken!.each do |kind, *args|
                case kind
                when :status then app.status(*args) unless errored
                when :headers then app.headers(*args)
                when :cookie then app.response.set_cookie(*args)
                else raise ArgumentError, "sesam: #{kind.inspect} is no write"
                end
            end
        end

        # What an answer to a passkey that does not verify is: WebAuthn's
        # error, which exists only where sesam/passkey was loaded.
        def self.unverified
            defined?(::WebAuthn::Error) ? [::WebAuthn::Error] : []
        end

        # Api's names, public or private, are sesam's: an application
        # defining one already would mean two things by it in its own
        # routes.
        def self.clashes!(app)
            names = Api.instance_methods(false) +
                    Api.private_instance_methods(false)
            taken = names.select do |name|
                (app.method_defined?(name) ||
                 app.private_method_defined?(name)) &&
                    app.instance_method(name).owner != Api
            end
            return if taken.empty?
            raise Sesam::Error, "sesam: the application already defines " \
                                "#{taken.join(", ")}, sesam's own (Web::Api)"
        end

        # Whether `method` (an UnboundMethod) takes `given` positional
        # arguments and no required keyword, read off its parameters,
        # never called: a hook's or a renderer's (Bind, Replies), so
        # that one unable to take sesam's call is refused at boot.
        def self.takes?(method, given)
            kinds = method.parameters.map(&:first)
            required = kinds.count(:req)
            !kinds.include?(:keyreq) && required <= given &&
                (kinds.include?(:rest) ||
                 required + kinds.count(:opt) >= given)
        end

        # `defaults`' methods the app does not have yet, as a module:
        # the hooks, each named sesam_*, so that a method of the
        # application's by that name is its hook and nothing else.
        def self.missing(app, defaults)
            methods = defaults.instance_methods(false).reject do |name|
                app.method_defined?(name) || app.private_method_defined?(name)
            end
            Defaults.new do
                methods.each { define_method(it, defaults.instance_method(it)) }
            end
        end
    end
end
