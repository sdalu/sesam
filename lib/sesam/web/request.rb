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
            include Holding
            include Signing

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

            # The application's Settings (`set :sesam`); Sesam::Error
            # naming the setting where it is none.
            def settings
                given = @app.settings.sesam
                return given if given.is_a?(Settings)
                raise Sesam::Error, "sesam: set :sesam to a Sesam::Settings " \
                                    "(it is a #{given.class})"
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

            def spend!(purpose, token, &)
                part(LinkRoutes).token_spent!(purpose, token, &)
            end

            # `name` told `kind` (sesam_notify) by the outbox's workers
            # (Settings#outbox), once the change is kept
            # (Store#after_commit) and off the request's thread: a
            # notice failing (a mail) fails no answer.
            def notify(name, kind)
                store { |opened| opened.after_commit { notice!(name, kind) } }
            end

            # `name` told `kind` by the outbox, now: for a change already
            # kept, or queued by its transaction (Store#after_commit).
            def notice!(name, kind)
                work = Detached.later(detached, :hook, :sesam_notify,
                                      name, kind)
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
            rescue Users::Error => e
                raise unless e.said.code == :user_unknown
                gone!(e)
            end

            # What the route acts for besides its caller, once it read
            # it: :invitation, :pending (a sign-in waiting for its second
            # proof, or being given one), whose user removed while the
            # route runs closes it (#gone!).
            def acting_for!(subject)
                @acting_for = subject
            end

            # The request's collaborator of `kind` (a Part: Limits,
            # Ceremony, Confirm, a route set), made once.
            def part(kind) = (@parts ||= {})[kind] ||= kind.new(self)

            # This request as a hook run by the outbox sees it
            # (Detached): a fresh application, the env allowlisted.
            def detached = Detached.of(@app)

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

            # A method of the application's (a helper, public or not),
            # called as a Method: __send__ hands a splatted argument whole
            # to a method defined from a block naming `it` (Ruby 3.4).
            def reach(name, ...) = @app.method(name).call(...)

            # A core call refusing a user removed while the route ran
            # (Users::Error user_unknown, `error`), answered as if the
            # request had never been admitted: 404 invitation_closed or
            # pending_closed for what it acts for (#acting_for!), else
            # the gate's 401 where the caller's own user is gone. Raised
            # again where none is: sesam's own failure.
            def gone!(error)
                case @acting_for
                when :invitation then refuse(404, :invitation_closed, "token")
                when :pending then refuse(404, :pending_closed, "pending")
                end
                user = @caller&.user
                raise error unless user && !with_users { it.exists?(user) }
                part(Gate).refused!
            end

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
