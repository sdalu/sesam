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
            # (Request#refused). Another RackMiddleware on
            # the same env (Rack::Cascade, a nested mount) makes its own
            # Request, so admits by its own Settings, and the Api of the
            # one around it is put back once its own answered; a refusal
            # it answered (Refused.answer?) is answered as it is, no write
            # of this one's on it.
            class Gated
                # The statuses Rack allows no body on.
                BARE = ::Rack::Utils::STATUS_WITH_NO_ENTITY_BODY

                def initialize(app, endpoint)
                    @app = app
                    @endpoint = endpoint
                end

                def call(env)
                    Refused.unfronted!(env)
                    Refused.answers!(env)
                    request = @endpoint.request(::Rack::Request.new(env))
                    around = env.fetch(API, nil)
                    begin
                        answered(env, request)
                    ensure
                        around ? env[API] = around : env.delete(API)
                    end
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
                def answered(env, request)
                    request.same_origin!
                    request.admit!
                    env[API] = request.api
                    own(env, request, @app.call(env))
                rescue Refused => e
                    request.refused(e)
                ensure
                    request.output.dropped!
                end

                # The application's `answer` (a Rack triplet), with what
                # `output` holds written over it (Output#applied!): a
                # status over the application's. At a status with no
                # body, the body is disposed of first, closed as Rack
                # would close it, so that what its close writes reaches
                # the answer too (#disposed).
                def written(answer, output)
                    status, headers, body = answer
                    code = output.status_written || status
                    body = disposed(body, output) if BARE.key?(code.to_i)
                    response = ::Rack::Response.new(body, status, headers)
                    written = output.applied!(response.headers)
                    response.status = written if written
                    entityless!(response)
                    response.finish
                end

                # The application's `answer`, written (#written), but for
                # a refusal a front behind made (Refused.fronted),
                # answered as it made it, `answer`'s body closed, whatever
                # wrapped it.
                def own(env, request, answer)
                    inner = Refused.fronted(env, request) or
                        return written(answer, request.output)
                    request.output.closed!(answer[2])
                    inner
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
