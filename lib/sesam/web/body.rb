# frozen_string_literal: true

require "json"

module Sesam
    module Web
        # A request's body as sesam reads it: a JSON object, {} for
        # none, of at most MAX bytes and holding only text, parsed once
        # an input and kept in its env (KEY) with the rack.input it was
        # read from, or the refusal of it, so that every later call,
        # the application's then sesam's, returns that object or raises
        # that refusal, and an env given another input (a copy a
        # middleware or a route dispatches) reads its own.
        module Body
            # Where a request keeps its body once parsed, or its refusal,
            # with the input it was read from.
            KEY = "sesam.body"

            # The most a body is read: past it, 413 body_too_large,
            # whatever its Content-Length says, the read itself stopping
            # there. A sign-in's body is a few hundred bytes, a
            # passkey's answer a few KiB.
            MAX = 64 * 1024

            module_function

            # `request`'s body as #of reads it, read once an input: what
            # the first read gave kept (KEY), the object or the Refused,
            # which every later read of the same rack.input raises
            # again. A refusal not kept would leave the bytes read, and
            # a second Request on the env would see {} where the first
            # answered a 422. An env copied with another input (Hash#merge
            # copies KEY too) reads that one.
            def kept(request) = raised(held(request))

            # What #kept reads of `request`, the object or the Refused,
            # returned, never raised.
            def held(request)
                env = request.env
                input = env[::Rack::RACK_INPUT]
                from, read = env[KEY]
                unless env.key?(KEY) && from.equal?(input)
                    read = read_or_refused(request)
                    env[KEY] = [input, read]
                end
                read
            end

            # `read` (#held's), raised where it is a Refused.
            def raised(read)
                raise read if read.is_a?(Refused)
                read
            end

            def read_or_refused(request)
                of(request)
            rescue Refused => e
                e
            end

            # `request`'s JSON object, raising Refused for a body
            # refused. A body is JSON, said so (415 else): a page
            # elsewhere can make a browser post text/plain, or a body
            # of no type at all, without a preflight, application/json
            # only after one no foreign origin passes. A request saying
            # no type is taken only with nothing in it (curl -X POST);
            # an empty body said to be something else is refused too: a
            # form posted empty is still a form.
            def of(request)
                text = bounded(request)
                unless request.media_type == "application/json" ||
                       typeless_empty?(request, text)
                    refuse(415, :body_not_said_json)
                end
                json_object(text)
            end

            # The body's bytes, at most MAX: a length said past it is
            # refused before any read, and a read past it after.
            def bounded(request)
                refuse(413, :body_too_large, most: MAX) if
                    request.content_length.to_i > MAX
                text = whole(request.body).to_s
                refuse(413, :body_too_large, most: MAX) if text.bytesize > MAX
                text
            end

            # Read from the start and left there, where the input can
            # rewind: an application reading the body before sesam, or
            # after, sees it whole. One that cannot is read from where
            # it stands.
            def whole(input)
                return if input.nil?
                rewinds = input.respond_to?(:rewind)
                input.rewind if rewinds
                input.read(MAX + 1)
            ensure
                input.rewind if rewinds
            end

            # Nothing said and nothing sent: Rack may have read a
            # typeless body as a form already, which its length still
            # tells.
            def typeless_empty?(request, text)
                request.media_type.nil? && text.empty? &&
                    request.content_length.to_i.zero?
            end

            def json_object(text)
                return {} if text.strip.empty?
                body = parsed(text)
                refuse(422, :body_not_object) unless body.is_a?(Hash)
                refuse(422, :body_not_text) unless text?(body)
                body
            end

            def parsed(text)
                JSON.parse(text)
            rescue JSON::ParserError
                refuse(422, :body_not_json)
            end

            # Whether every string in `value`, key or value at any
            # depth, is valid UTF-8 free of NUL: JSON lets invalid bytes
            # through and \u0000 in, and a regex raises on the one, a
            # store's driver on the other.
            def text?(value)
                case value
                when String then value.valid_encoding? && !value.include?("\0")
                when Hash
                    value.all? { |key, item| text?(key) && text?(item) }
                when Array then value.all? { text?(it) }
                else true
                end
            end

            def refuse(status, code, **values)
                raise Refused.new(status, Message.new(code:, values:), "body")
            end
        end
    end
end
