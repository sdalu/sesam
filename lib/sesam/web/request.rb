# frozen_string_literal: true

module Sesam
    module Web
        # One request as sesam sees it, kept in its env (KEY), never in
        # the application's instance variables, which are its own: the
        # caller the gate admitted, the body read once, the Settings and
        # the store. sesam's routes call it directly, so that a method of
        # the application's named as one of Api's changes no route of
        # sesam's. It reaches the application through request, response,
        # headers, settings, its Replies (refuse, parsed_body) and Hooks.
        class Request
            # Where a request keeps its Request.
            KEY = "sesam.request"

            # The Request of `app`'s current request, made at its first
            # call.
            def self.of(app) = app.request.env[KEY] ||= new(app)

            # The caller whole (Access::Caller): nil before the gate.
            attr_reader :caller

            def initialize(app)
                @app = app
            end

            def settings = @app.settings.sesam

            def store(&) = settings.store(&)

            # The request's body (Replies#parsed_body), read once.
            def body = @body ||= reach(:parsed_body)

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

            # Whether the caller came by a credential (a key, a session).
            def credential? = @caller&.verdict == :credential

            # A user, not the LAN: a password and a passkey belong to
            # one. To change one (`proof`), by their own proof: a
            # session given on their behalf (a link, someone acting as
            # them) reads them but changes neither. A route the gate
            # was not run for has no caller: no user either.
            def user!(proof: true)
                refuse(403, :user_required) unless credential?
                refuse(403, :proof_required) if proof && @caller.marked?
                who
            end

            # A user changing a way in (a password, a passkey, an app):
            # by a session of their own (#user!), never a key, 403
            # session_required else: a key left in a script must not
            # move the account's way back in.
            def session_user!
                user!.tap { refuse(403, :session_required) if key? }
            end

            # Whether the caller came by a key.
            def key? = @caller&.how == "key"

            # The caller by their own proof (not the LAN, not a
            # session given on their behalf), given at most `within`
            # seconds ago (Settings#fresh_for unless said). 403
            # proof_required else; a key gives no moment, so it is
            # never fresh. Not enough for a change of a way in, where
            # a password is asked of whoever has one (#confirm!).
            def fresh!(within: settings.fresh_for)
                name = user!
                issued = @caller.issued
                fresh = issued && issued >= Stamp.ms(Time.now - within)
                refuse(403, :proof_required) unless fresh
                name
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
            # against MESSAGES, then handed to the application's refuse.
            def refuse(status, code, field = nil, **values)
                reach(:refuse, status, Message.new(code:, values:), field)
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

            # What a Part reaches of the application: its answer
            # (Replies#answer), the status, headers and response, the
            # params, and its hooks (Hooks), its own where it has one.
            def answer(data) = reach(:answer, data)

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
        end
    end
end
