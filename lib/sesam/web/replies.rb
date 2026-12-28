# frozen_string_literal: true

require "json"

module Sesam
    module Web
        # How the routes answer, and how a refusal reads: an object given
        # the Endpoint (`replies:`), of this class or a subclass of its,
        # which the Endpoint freezes and checks once. Each renderer takes
        # the request's Context and what it renders, and returns the
        # media type and the body, two Strings; sesam sets the status
        # (the refusal's own on a refusal: Refused#status) and every
        # other header. Here, where the application says nothing: JSON,
        # { data } on success, { error, field, code, values } on a
        # refusal, both sent as application/json. A public method of the
        # subclass's that renders nothing of sesam's is refused at boot
        # (Endpoint): a renderer never called.
        class Replies
            JSON_TYPE = "application/json"

            def answer(_ctx, data) = [JSON_TYPE, JSON.generate({ data: })]

            # What a Refused answers (Request#refused): the English, the
            # field, and the code and values ({} for none) a page
            # translates by.
            def refusal(_ctx, failed)
                [JSON_TYPE,
                 JSON.generate({ error: failed.message, field: failed.field,
                                 code: failed.code, values: failed.values })]
            end

            # The renderers, by name.
            NAMES = instance_methods(false).freeze
        end

        # How a Request (Request's) renders through its Endpoint's
        # Replies: an answer, written to its Output, and a refusal's
        # answer whole, made apart from it.
        module Rendering
            # `data` rendered as an answer (Replies#answer), its media
            # type the Output's Content-Type, its body returned.
            def answer(data) = render(:answer, data)

            # The answer to `failed` (a Refused), sesam's whole, as
            # Output#answer makes it: an Output of its own, holding the
            # writes the refusal owns (Refused#owned; else those the
            # request's Output holds unclaimed, Output#owned!), its
            # status, and the media type and body its renderer gives it,
            # marked in the env as a refusal's (Refused.answered), and
            # as this Request's (Refused.fronted!). No
            # write of the request's Output reaches it, made before the
            # refusal or past it, and none is taken from there: what
            # becomes of those is the front's rule.
            def refused(failed)
                output = Output.new(failed.owned || @output.owned!)
                output.status(failed.status)
                output.body = render(:refusal, failed, output)
                answer = output.answer(head: http.head?)
                Refused.fronted!(env, self, Refused.answered(env, answer))
            end

            private

            # `name` (answer, refusal) rendered by the Endpoint's Replies,
            # given the Context: its media type `output`'s Content-Type,
            # its body returned. Sesam::Error for a result that is not
            # those two Strings.
            def render(name, given, output = @output)
                rendered = rendering(name, given)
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

            # What renderer `name` returns, given the Context and
            # `given`, the request's Output sealed meanwhile
            # (Output#sealed): a write through its Context (a sign-in)
            # is AnswerError naming it. So is a Refused the refusal's
            # renderer raises: a refusal rendered has no other to answer
            # in its place.
            def rendering(name, given)
                @output.sealed("replies' #{name}") do
                    theirs(@endpoint.replies, name, context, given)
                end
            rescue Refused => e
                raise unless name == :refusal
                raise AnswerError, "sesam: replies' refusal raised a " \
                                   "refusal (#{e.code}) as it rendered one"
            end
        end
    end
end
