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
    end
end
