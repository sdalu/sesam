# frozen_string_literal: true

require "sesam/web"

module Sesam
    module Web
        # sesam's front for a bare Rack application: in a config.ru,
        # `use Sesam::Web::RackMiddleware, settings:, hooks:, replies:`
        # then `run` the application. The Endpoint is made of what it is
        # given (Endpoint.new: the whole check, BindError naming the
        # first failure) when the stack is built, so that a
        # configuration sesam cannot serve stops the boot, and no
        # RackMiddleware exists without one. A request for one of sesam's
        # routes is the Endpoint's (Middleware); every other is gated
        # (Gated) before the application, always: an application, or a
        # part of one, open to all is mounted outside it, by a
        # middleware before it in the stack or in a `map` branch beside
        # the one that `use`s it (a `map` beside a `use` at the top of
        # one Rack::Builder sits behind it, gated). The application
        # reaches the request's Api as `env.fetch("sesam.api")` (API).
        class RackMiddleware < Middleware
            # Where the application finds the request's Api in its env.
            API = "sesam.api"

            # The Endpoint it serves with, checked and frozen.
            attr_reader :endpoint

            def initialize(app, settings:, hooks: Hooks.new,
                           replies: Replies.new)
                endpoint = Endpoint.new(settings:, hooks:, replies:)
                super(Gated.new(app, endpoint), endpoint)
            end

            # The application behind a RackMiddleware, each request
            # admitted before it: a Request of the Endpoint's made, its
            # gate run (same_origin!, then admit!), its Api handed in the
            # env (API) for the application's call alone, and what that
            # call wrote of its Output written to the application's
            # answer. A Refused raised there, by the gate or by the
            # application (api.user!), is answered as sesam's refusal
            # (Request#refused). The call is the request's one dispatch:
            # once it ended, its Api is past it (Output#ended!: a
            # streamed body's, a middleware's that kept it); a front
            # dispatching it again from within (a RackMiddleware mounted
            # behind the application) is AnswerError (Dispatched), which
            # the call raises again as it ends, whatever the application
            # made of it.
            class Gated
                # The statuses Rack allows no body on.
                BARE = ::Rack::Utils::STATUS_WITH_NO_ENTITY_BODY

                # The status of BARE whose body is no entity's but what
                # the server hands the connection to (an upgrade's, a
                # WebSocket's): the application's, kept.
                SWITCHING = 101

                def initialize(app, endpoint)
                    @app = app
                    @endpoint = endpoint
                end

                def call(env)
                    record = Dispatched.of(env)
                    request = @endpoint.request(::Rack::Request.new(env))
                    answered(env, record.joined(request), record)
                ensure
                    env.delete(API)
                end

                private

                # The application's answer to `env`, its request's writes
                # over it (#written); none for an exception that leaves
                # it, whatever its class (a ScriptError, an AnswerError
                # rendering a refusal among them), which takes them
                # unwritten (Output#dropped!), so that no answer made in
                # its place (a 500 of a middleware rescuing it) carries
                # one. A refusal's answer carries none either: what it
                # owns is its own.
                def answered(env, request, record)
                    request.same_origin!
                    request.admit!
                    env[API] = request.api
                    own(record, request, @app.call(env))
                rescue Refused => e
                    record.raised!
                    request.refused(e)
                ensure
                    request.output.dropped!
                    request.output.ended!
                end

                # The application's `answer` (a Rack triplet), with what
                # `output` holds written over it (Output#applied!): a
                # status over the application's. At a status with no
                # body, the body is disposed of first, closed as Rack
                # would close it, so that what its close writes reaches
                # the answer too (#disposed); a 101's is kept (SWITCHING).
                def written(answer, output)
                    status, headers, body = answer
                    code = (output.status_written || status).to_i
                    body = disposed(body, output) if bare?(code)
                    response = ::Rack::Response.new(body, status, headers)
                    written = output.applied!(response.headers)
                    response.status = written if written
                    entityless!(response)
                    finished(response, body)
                end

                # Whether an answer at `code` carries no body at all.
                def bare?(code) = BARE.key?(code) && code != SWITCHING

                # `response` as a Rack triplet, `body` its body still at a
                # 101, where Response#finish would close it.
                def finished(response, body)
                    return response.finish unless response.status == SWITCHING
                    [response.status, response.headers, body]
                end

                # The application's `answer`, written (#written), but for
                # a request dispatched again from within (Dispatched
                # #raised!), whose AnswerError leaves, `answer`'s body
                # closed.
                def own(record, request, answer)
                    record.raised!
                    written(answer, request.output)
                        .tap { request.output.stood! }
                rescue AnswerError
                    request.output.closed!(answer[2])
                    raise
                end

                # `body`, closed (Output#closed!), as an answer with no
                # body has it: none.
                def disposed(body, output)
                    output.closed!(body)
                    []
                end

                # `response` without the entity headers Rack forbids on
                # a status with no body (a 304's, a 204's), whatever its
                # body: Response#finish strips them off an enumerable
                # one only, and a write of `output`'s (api.answer's
                # Content-Type) would reach a streaming one.
                def entityless!(response)
                    return unless BARE.key?(response.status)
                    response.delete_header(::Rack::CONTENT_TYPE)
                    response.delete_header(::Rack::CONTENT_LENGTH)
                end
            end
        end
    end
end
