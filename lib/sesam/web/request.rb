# frozen_string_literal: true

module Sesam
    module Web
        # One request as sesam sees it, kept in its env (KEY) by the
        # application instance that made it, never in the application's
        # instance variables, which are its own: the caller the gate
        # admitted, the body read once, the Settings and the store.
        # Another application seeing the same env (Rack::Cascade, a
        # middleware) has its own, with its own Settings and gate.
        # sesam's routes call it directly, so that a method of
        # the application's named as one of Api's changes no route of
        # sesam's. It reaches the application through request, settings,
        # the Replies it declares and its Hooks; what it writes of the
        # answer goes to its Output, which the application's front writes
        # to the response (Web.applied!).
        class Request
            include CallerRules
            include Gone
            include Holding
            include Signing

            # Where a request keeps its Requests, one an application
            # instance.
            KEY = "sesam.request"

            # The Request of `app`'s current request where one was made
            # (#of), nil else: none is made here.
            def self.kept(app) = app.request.env[KEY]&.[](app)

            # The Request of `app`'s current request, made at its first
            # call: `app`'s own, the instance compared by identity, and
            # served with the Settings its class is bound with (Bind's
            # mark). BindError where `app`'s class is not bound with
            # the Settings it holds (Web.bind): an application run
            # without its checks serves no route nor helper of sesam's.
            def self.of(app)
                bound = Bind.bound!(app.settings)
                kept = app.request.env[KEY] ||= {}.compare_by_identity
                kept[app] ||= new(app, bound)
            end

            # The caller whole (Access::Caller): nil before the gate.
            attr_reader :caller

            # The application's Settings (`set :sesam`), as Web.bind
            # checked them: read once, never again from the setting,
            # which might answer otherwise.
            attr_reader :settings

            # What the request writes of its answer (Output).
            attr_reader :output

            def initialize(app, settings)
                @app = app
                @settings = settings
                @output = Output.new
            end

            # The request's body (Body.of), read once a request and
            # kept in its env (Body::KEY): every application seeing the
            # env reads the same bytes by the same rules.
            def body = @body ||= env[Body::KEY] ||= Body.of(http)

            # Who is calling: a user's name, lan:ADDR, or nil before the
            # gate.
            def who = @caller&.name

            # The caller admitted (Gate#caller!), kept for the route
            # (#caller); once a request, whoever asks it first (the
            # application's before filter, sesam's route).
            def admit!
                return if @admitted
                @caller = part(Gate).caller!
                @admitted = true
                nil
            end

            # A write a browser makes for a page of another origin
            # refused (Gate#same_origin!), once a request.
            def same_origin!
                return if @same_origin
                part(Gate).same_origin!
                @same_origin = true
            end

            # Whether the route asked is one of sesam's open to all
            # (Web.open?).
            def open? = Web.open?(http.request_method, http.path_info)

            # Who the caller is and how they came, as GET /session says
            # it.
            def came
                { name: who, via: @caller.verdict.to_s, how: @caller.how,
                  by: @caller.by }
            end

            # The caller's name, confirmed for a sensitive change, as
            # Confirm#caller! rules; given a block, the change it makes
            # (given the name and the store) in the confirmation's
            # transaction (Confirm#changed!), a Change of `kind`, the
            # application's own, as Change.applications! marks it.
            def confirm!(given, by: nil, within: settings.fresh_for,
                         kind: nil)
                within!(within)
                own = Change.applications!(kind)
                confirm = part(Confirm)
                return confirm.caller!(given, by:, within:, kind:) unless
                    block_given?
                confirm.changed!(given, own, by:, within:) do |user, store|
                    yield user, store
                    user
                end
            end

            # A one-shot link's token, an application's token, and one
            # spent, as LinkRoutes make and spend them.
            def link(name, by: who) = part(LinkRoutes).link_issued(name, by:)

            def token(purpose, name, data: "", seconds: 3600)
                part(LinkRoutes).token_issued(purpose, name, data:, seconds:)
            end

            def spend!(purpose, token, kind: nil, &)
                part(LinkRoutes).token_spent!(purpose, token, kind:, &)
            end

            # `name` told `kind` (sesam_notify) by the outbox's workers
            # (Settings#outbox), once the change is kept
            # (Store#after_commit) and off the request's thread: a
            # notice failing (a mail) fails no answer. `kind` is one of
            # sesam's (Change::KINDS), so that a route naming one the
            # list lacks fails at once; ArgumentError else.
            def notify(name, kind)
                unless Change::KINDS.include?(kind)
                    raise ArgumentError, "notify: #{kind.inspect} is no " \
                                         "kind of sesam's (KINDS)"
                end
                store { |opened| opened.after_commit { notice!(name, kind) } }
            end

            # `name` told `kind`, and what its change told (Change#tell)
            # as keywords, by the outbox, now: for a change already
            # kept, or queued by its transaction (Store#after_commit).
            def notice!(name, kind, **data)
                work = Detached.later(detached, :hook, :sesam_notify,
                                      name, kind, **data)
                settings.outbox.deliver(Outbox::Event.new(kind: :notify, work:))
            end

            # A refusal sesam makes, the Message made here, checked
            # against MESSAGES, raised as sesam's own Refused: never a
            # method of the application's, which might return and let
            # the refused caller through. The application renders it
            # (Replies#refusal), and that alone.
            def refuse(status, code, field = nil, **values)
                raise Refused.new(status, Message.new(code:, values:), field)
            end

            # A route of sesam's answered: the gate run (#same_origin!,
            # then #admit! unless the route is `open`), then `action` of
            # the request's `set` (a Part's ROUTES, Web.draw), what it
            # answers the Output's body.
            def run(set, action, open: false)
                same_origin!
                admit! unless open
                @output.body = part(set).public_send(action)
            rescue Users::Error => e
                raise unless e.said.code == :user_unknown
                gone!(e)
            end

            # The request's collaborator of `kind` (a Part: Limits,
            # Ceremony, Confirm, a route set), made once.
            def part(kind) = (@parts ||= {})[kind] ||= kind.new(self)

            # This request as a hook run by the outbox sees it
            # (Detached): a fresh application, the env allowlisted.
            def detached = Detached.of(@app)

            # What a Part reaches of the application: its answer and its
            # refusal as it renders them (#render), the params, and its
            # hooks (Hooks), its own where it has one; and what it writes
            # of the answer, the status, headers and cookies, to the
            # Output.
            def answer(data) = render(:answer, data)

            # The refusal `failed` rendered, the Output's body.
            def refusal(failed) = @output.body = render(:refusal, failed)

            def status(code) = @output.status(code)

            def headers(given) = @output.headers(given)

            def cookie(name, value) = @output.cookie(name, value)

            def params = @app.params

            # The application's own setting `name` (a Sinatra setting).
            def setting(name) = @app.settings.public_send(name)

            def hook(name, ...)
                unless Hooks.method_defined?(name)
                    raise ArgumentError, "sesam: #{name} is no hook"
                end
                reach(name, ...)
            end

            # The application's Rack request, and its env.
            def http = @app.request

            def env = http.env

            private

            # A method of the application's (a helper, public or not),
            # called as a Method: __send__ hands a splatted argument whole
            # to a method defined from a block naming `it` (Ruby 3.4).
            def reach(name, ...) = @app.method(name).call(...)

            # `name` (answer, refusal) rendered by the application's
            # declared module (Replies.declared: what it checks is what
            # is found here, a public method, inherited or not), run as
            # the application (its content_type, status), else by
            # Replies: what the Output holds is written first, so that
            # the renderer writes over it.
            def render(name, ...)
                Web.applied!(@app, @output)
                replies = Replies.declared(@app.settings.sesam_replies)
                replies = Replies unless replies.public_method_defined?(name)
                replies.instance_method(name).bind_call(@app, ...)
            end
        end
    end
end
