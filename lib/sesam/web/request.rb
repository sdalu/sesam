# frozen_string_literal: true

module Sesam
    module Web
        # One request as sesam sees it, made by its Endpoint
        # (Endpoint#request) from its Rack request and kept by the front
        # in its env (KEY), never in the application's instance
        # variables, which are its own: the caller the gate admitted,
        # the body read once, the Settings and the store. Another
        # application seeing the same env (Rack::Cascade, a middleware)
        # has its own, with its own Endpoint and gate. sesam's routes
        # call it directly; the application calls its Api. It holds no
        # framework's object: it reaches the application through its
        # Endpoint's hooks and renderer alone, and what it writes of the
        # answer goes to its Output, which the front writes to its
        # response.
        class Request
            include CallerRules
            include Gone
            include Holding
            include Reading
            include Signing

            # Where a front keeps a request's Requests in its env.
            KEY = "sesam.request"

            # The caller whole (Access::Caller): nil before the gate.
            attr_reader :caller

            # The Endpoint serving it, and its Rack request
            # (::Rack::Request).
            attr_reader :endpoint, :http

            # What the request writes of its answer (Output), and what
            # the application calls of it (`api`: an Api, one).
            attr_reader :output, :api

            def initialize(endpoint, http, api: Api)
                @endpoint = endpoint
                @http = http
                @api = api.new(self)
                @output = Output.new
            end

            # The Endpoint's Settings, as it checked them.
            def settings = @endpoint.settings

            # Who is calling: a user's name, lan:ADDR, or nil before the
            # gate.
            def who = @caller&.name

            # The caller admitted (Gate#caller!), kept for the route
            # (#caller); once a request, whoever asks it first (the
            # front, ahead of the application; sesam's route).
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

            # `name` told `kind` (the notify hook) by the outbox's workers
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
                work = Detached.later(detached, :hook, :notify,
                                      name, kind, **data)
                settings.outbox.deliver(Outbox::Event.new(kind: :notify, work:))
            end

            # A refusal sesam makes, the Message made here, checked
            # against MESSAGES, raised as sesam's own Refused: never a
            # method of the application's, which might return and let
            # the refused caller through. The application renders it
            # (Replies#refusal), and that alone. It carries the writes
            # it owns made before it (Output#owned!).
            def refuse(status, code, field = nil, **values)
                raise Refused.new(status, Message.new(code:, values:), field,
                                  owned: @output.owned!)
            end

            # A route of sesam's answered: the gate run (#same_origin!,
            # then #admit! unless the route is `open`), then `action` of
            # the request's `set` (a Part's ROUTES, matched by Web::TABLE),
            # given the route's `params` (its path's captures), what it
            # answers the Output's body.
            def run(set, action, open: false, params: {})
                @params = params
                same_origin!
                admit! unless open
                @output.body = part(set).public_send(action)
            rescue Users::Error => e
                raise if theirs?(e) || e.said.code != :user_unknown
                gone!(e)
            end

            # The request's collaborator of `kind` (a Part: Limits,
            # Ceremony, Confirm, a route set), made once.
            def part(kind) = (@parts ||= {})[kind] ||= kind.new(self)

            # This request as a hook run by the outbox sees it
            # (Detached): the env allowlisted.
            def detached = Detached.of(self)

            # What a Part reaches of the application: its answer and its
            # refusal as the Endpoint's Replies render them (#render), the
            # route's params, and its hooks (Hooks); and what it writes
            # of the answer, the status, headers and cookies, to the
            # Output.
            def answer(data) = render(:answer, data)

            # The answer to `failed` (a Refused), sesam's whole, as
            # Output#answer makes it: an Output of its own, holding the
            # writes the refusal owns (Refused#owned; else those the
            # request's Output holds unclaimed, Output#owned!), its
            # status, and the media type and body its renderer gives it,
            # marked in the env as a refusal's (Refused.answered). No
            # write of the request's Output reaches it, made before the
            # refusal or past it, and none is taken from there: what
            # becomes of those is the front's rule.
            def refused(failed)
                output = Output.new(failed.owned || @output.owned!)
                output.status(failed.status)
                output.body = render(:refusal, failed, output)
                Refused.answered(env, output.answer(head: http.head?))
            end

            def status(code) = @output.status(code)

            def headers(given) = @output.headers(given)

            def cookie(name, value) = @output.cookie(name, value)

            # The route's params (#run); none outside one of sesam's.
            def params = @params || {}

            # Hook `name` of the Endpoint's, given the Context first,
            # called as a Method: __send__ hands a splatted argument
            # whole to a method defined from a block naming `it` (Ruby
            # 3.4).
            def hook(name, ...)
                unless Hooks::NAMES.include?(name)
                    raise ArgumentError, "sesam: #{name} is no hook"
                end
                theirs(@endpoint.hooks.method(name), :call, context, ...)
            end

            private

            # `name` (answer, refusal) rendered by the Endpoint's Replies,
            # given the Context: its media type `output`'s Content-Type,
            # its body returned. Sesam::Error for a result that is not
            # those two Strings.
            def render(name, given, output = @output)
                rendered = theirs(@endpoint.replies, name, context, given)
                type, body = rendered if rendered.is_a?(Array)
                unless rendered.is_a?(Array) && rendered.size == 2 &&
                       type.is_a?(String) && body.is_a?(String)
                    raise Sesam::Error, "sesam: replies' #{name} returns " \
                                        "[media_type, body], two Strings, " \
                                        "not #{rendered.class}"
                end
                output.headers("content-type" => type)
                body
            end
        end
    end
end
