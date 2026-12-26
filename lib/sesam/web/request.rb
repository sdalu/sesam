# frozen_string_literal: true

require "uri"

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

            # What a browser's Sec-Fetch-Site says of a request made for
            # this application: by its own page, or by the person (an
            # address typed, a bookmark). same-site is another origin:
            # a sibling under the same domain is not this application.
            OWN_FETCH = %w[same-origin none].freeze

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

            # Admits the caller, kept for the route (#caller), or refuses
            # it: WWW-Authenticate, and the browser's ways in for a
            # sign-in screen to offer (empty for none), `recover` among
            # them where a link may be asked for (Settings#recovery).
            def admit!
                @caller = settings.access.caller_for(env)
                return unless @caller.refused?
                reach(:headers, "WWW-Authenticate" => settings.realm,
                                settings.sign_in_header => ways_in.join(" "))
                refuse(401, :sign_in_required)
            end

            # The caller as their credential says, nil for one refused,
            # read again: a route open to all (signing out) reads it
            # without refusing anyone.
            def read_caller
                @caller = settings.access.caller_for(env)
                @caller = nil if @caller.refused?
                @caller
            end

            # A write a browser makes for a page of another origin is
            # refused (403), open route or not: a page elsewhere must not
            # drive a LAN browser into acting, nor sign it in as someone
            # else. The browser says where the page is in Sec-Fetch-Site,
            # which it sends over https only, and in Origin, which it
            # sends over plain http too; no page can set either. A
            # program sends neither and passes.
            def same_origin!
                return if http.get? || http.head? || http.options?
                return if own_origin?
                refuse(403, :cross_origin)
            end

            def open? = OPEN.include?([http.request_method, http.path_info])

            # The browser signed in as `name`: a session (the name, signed;
            # no secret in it) scoped to the mount; 404 where there is no
            # session to give. `how` says how (Session::HOWS): an
            # application giving one on a user's behalf says "link" or
            # "as", and `by` whom, which marks it (Session::MARKED).
            def signed_in!(name, how:, by: nil)
                session = settings.session or refuse(404, :sign_in_off)
                now = Time.now
                @app.response.set_cookie(
                    session.cookie,
                    session.cookie_for(name, settings.mount, how:, by:, now:)
                )
                @caller = Access::Caller.new(verdict: :credential, name:,
                                             user: name, how:, by:,
                                             issued: Stamp.ms(now))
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

            # The caller by their own proof (not the LAN, not a
            # session given on their behalf), given at most `within`
            # seconds ago (Settings#fresh_for unless said). 403
            # proof_required else; a key gives no moment, so it is
            # never fresh. Not enough for a change of a way in, where
            # a password is asked of whoever has one (#confirm!).
            def proof!(within: settings.fresh_for)
                name = user!
                issued = @caller.issued
                fresh = issued && issued >= Stamp.ms(Time.now - within)
                refuse(403, :proof_required) unless fresh
                name
            end

            # The caller's name, confirmed for a sensitive change, as
            # Confirm#caller! rules.
            def confirm!(given, by: nil, within: settings.fresh_for)
                part(Confirm).caller!(given, by:, within:)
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

            # A refusal sesam makes, the Message made here, checked
            # against MESSAGES, then handed to the application's refuse.
            def refuse(status, code, field = nil, **values)
                reach(:refuse, status, Message.new(code:, values:), field)
            end

            # A route of sesam's answered: `action` of the request's `set`
            # (a Part's ROUTES, Web.draw).
            def run(set, action) = part(set).public_send(action)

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

            def env = http.env

            private

            # A method of the application's (a helper, public or not),
            # called as a Method: __send__ hands a splatted argument whole
            # to a method defined from a block naming `it` (Ruby 3.4).
            def reach(name, ...) = @app.method(name).call(...)

            def http = @app.request

            # Whether the page asking is this application's: by
            # Sec-Fetch-Site where the browser sends it, its own verdict;
            # else by Origin, absent for no page at all (a program, a
            # link followed), "null" for one that hides where it is.
            def own_origin?
                fetch = env["HTTP_SEC_FETCH_SITE"]
                return OWN_FETCH.include?(fetch) if fetch
                origin = env["HTTP_ORIGIN"] or return true
                own_origins.include?(origin_of(origin))
            end

            # The origins this request was asked by, whole: another port
            # or scheme of the same host is another application, as
            # same-site is. Its Host, which only the application's host
            # authorization vouches for, and the host a proxy says it
            # forwarded, each at the scheme the request came by (a proxy
            # ending TLS says https), and the origin passkeys are bound
            # to, which a proxy renaming the Host still leaves. A page
            # can set none of these headers without a preflight, so none
            # needs a proxy trusted. The port is the one each authority
            # writes, never Rack's #port, which reads the client's own
            # out of a Forwarded `for`.
            def own_origins
                scheme = http.scheme
                [http.host_authority, http.forwarded_authority]
                    .filter_map { origin_of("#{scheme}://#{it}") if it } +
                    [origin_of(settings.passkey&.origin.to_s)].compact
            end

            # An origin as compared: its scheme, its host in lower case,
            # its port (the scheme's own where none is written); nil for
            # none ("null"), an empty host, or one unreadable.
            def origin_of(uri)
                parsed = URI(uri)
                host = parsed.host&.downcase
                return if parsed.scheme.nil? || host.nil? || host.empty?
                [parsed.scheme.downcase, host, parsed.port]
            rescue URI::InvalidURIError
                nil
            end

            def ways_in
                settings.accept.sign_in +
                    (settings.recovery ? ["recover"] : [])
            end
        end
    end
end
