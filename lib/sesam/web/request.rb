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
        # sesam's. It reaches the application through request, response,
        # headers, settings, the Replies it declares and its Hooks.
        class Request
            include CallerRules

            # Where a request keeps its Requests, one an application
            # instance.
            KEY = "sesam.request"

            # The Request of `app`'s current request, made at its first
            # call: `app`'s own, the instance compared by identity.
            def self.of(app)
                kept = app.request.env[KEY] ||= {}.compare_by_identity
                kept[app] ||= new(app)
            end

            # The caller whole (Access::Caller): nil before the gate.
            attr_reader :caller

            def initialize(app)
                @app = app
            end

            def settings = @app.settings.sesam

            def store(&) = settings.store(&)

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

            # The caller as their credential says, nil for one refused,
            # read again: a route open to all (signing out) reads it
            # without refusing anyone.
            def read_caller
                @caller = settings.access.caller_for(env)
                @caller = nil if @caller.refused?
                @caller
            end

            # Whether the route asked is one of sesam's open to all
            # (Web.open?).
            def open? = Web.open?(http.request_method, http.path_info)

            # The browser signed in as `name`: a session (the name, signed;
            # no secret in it) scoped to the mount; 404 where there is no
            # session to give. `how` says how (Proofs::HOWS): an
            # application giving one on a user's behalf says "link" or
            # "as", and `by` whom, which marks it (Session::MARKED).
            def sign_in(name, how:, by: nil)
                session = settings.session or refuse(404, :sign_in_off)
                name = kept(name)
                now = Time.now
                @app.response.set_cookie(
                    session.cookie, cookie_of(session, name, how:, by:, now:)
                )
                @caller = Access::Caller.new(verdict: :credential, name:,
                                             user: name, how:, by:,
                                             issued: Stamp.ms(now))
            end

            # Who the caller is and how they came, as GET /session says
            # it.
            def came
                { name: who, via: @caller.verdict.to_s, how: @caller.how,
                  by: @caller.by }
            end

            # The caller's name, confirmed for a sensitive change, as
            # Confirm#caller! rules; given a block, the change it makes
            # (given the name and the store) in the confirmation's
            # transaction (Confirm#changed!).
            def confirm!(given, by: nil, within: settings.fresh_for)
                confirm = part(Confirm)
                return confirm.caller!(given, by:, within:) unless
                    block_given?
                name = nil
                confirm.changed!(given, by:, within:) do |user, store|
                    name = user
                    yield user, store
                end
                name
            end

            # A one-shot link's token, an application's token, and one
            # spent, as LinkRoutes make and spend them.
            def link(name, by: who) = part(LinkRoutes).link_issued(name, by:)

            def token(purpose, name, data: "", seconds: 3600)
                part(LinkRoutes).token_issued(purpose, name, data:, seconds:)
            end

            def spend!(purpose, token)
                part(LinkRoutes).token_spent!(purpose, token)
            end

            # `name` told `kind` (sesam_notify) by the outbox's workers
            # (Settings#outbox), once the change is kept and off the
            # request's thread: a notice failing (a mail) fails no
            # answer.
            def notify(name, kind)
                work = -> { hook(:sesam_notify, name, kind) }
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
            # the request's `set` (a Part's ROUTES, Web.draw).
            def run(set, action, open: false)
                same_origin!
                admit! unless open
                part(set).public_send(action)
            end

            # The request's collaborator of `kind` (a Part: Limits,
            # Ceremony, Confirm, a route set), made once.
            def part(kind) = (@parts ||= {})[kind] ||= kind.new(self)

            # What a Part reaches of the application: its answer and its
            # refusal as it renders them (#render), the status, headers
            # and response, the params, and its hooks (Hooks), its own
            # where it has one.
            def answer(data) = render(:answer, data)

            def refusal(failed) = render(:refusal, failed)

            def status(code) = @app.status(code)

            def headers(...) = @app.headers(...)

            def response = @app.response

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

            # The user `name` finds, as the store keeps their name
            # (Users#named, whatever its case); Users::Error
            # user_unknown for none: a session is never given under a
            # second spelling, nor to nobody.
            def kept(name)
                settings.with_users { it.named(name) } or
                    raise Users::Error.new(:user_unknown, name: name.to_s)
            end

            # `name`'s session cookie, given under their generations as
            # they are now (Users#gens).
            def cookie_of(session, name, now:, **marked)
                gens = settings.with_users { it.gens(name) }
                session.cookie_for(name, settings.mount, gens:, now:, **marked)
            end

            # A method of the application's (a helper, public or not),
            # called as a Method: __send__ hands a splatted argument whole
            # to a method defined from a block naming `it` (Ruby 3.4).
            def reach(name, ...) = @app.method(name).call(...)

            # `name` (answer, refusal) rendered by the application's
            # declared module (Replies.declared), run as the application
            # (its content_type, status), else by Replies.
            def render(name, ...)
                replies = Replies.declared(@app.settings.sesam_replies)
                replies = Replies unless replies.method_defined?(name)
                replies.instance_method(name).bind_call(@app, ...)
            end
        end
    end
end
