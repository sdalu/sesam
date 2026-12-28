# frozen_string_literal: true

module Sesam
    module Web
        # What a request of sesam's writes of its answer (Request#output),
        # kept apart from any framework's response: each write in the
        # order it was made, a status, headers (a later one replacing an
        # earlier of the same name), a cookie (its own Set-Cookie line,
        # a cookie set twice sent twice), and the body answered. The
        # answer of one of sesam's routes is made of it whole (#answer); for
        # the application's own route, the front writes what is pending to
        # its own response (SinatraExtension.applied!), taking it once
        # (#taken!), so that no write reaches it twice.
        class Output
            # What every answer of sesam's routes says of caching.
            NO_STORE = %w[cache-control no-store].freeze

            # The body answered (Request#run, Request#refusal); nil before.
            attr_accessor :body

            def initialize
                @writes = []
            end

            # The answer's status, `code`.
            def status(code) = written(:status, code)

            # `given` (a Hash of names to values) among the headers.
            def headers(given) = written(:headers, given)

            # The cookie `name` set to `value` (a Hash, Rack's: value,
            # path, expires...), a Set-Cookie line of its own.
            def cookie(name, value) = written(:cookie, name, value)

            # The answer of one of sesam's routes whole, as
            # Endpoint#call answers it ([status, headers, body]): the
            # writes taken (#taken!) in the order made, a cookie set
            # twice its own Set-Cookie line each time, then the body's
            # Content-Length, then `Cache-Control: no-store` over any
            # other, so that no cache on the way, nor the browser's,
            # keeps what a sign-in, a session or a refusal answers.
            # `head`: the answer to a HEAD, its GET's headers with no
            # body.
            def answer(head: false)
                response = ::Rack::Response.new
                taken!.each { written!(response, *it) }
                response.write(@body.to_s)
                status, headers, body = response.finish
                headers.delete(NO_STORE.first)
                headers.store(*NO_STORE)
                [status, headers, head ? [] : body]
            end

            # The writes not taken yet, in the order made, each its kind
            # (:status, :headers, :cookie) then its arguments; none are
            # left pending.
            def taken!
                taken = @writes.freeze
                @writes = []
                taken
            end

            private

            # A write (#taken!) made to `response` (::Rack::Response).
            def written!(response, kind, *args)
                case kind
                when :status then response.status = args.first
                when :headers then response.headers.merge!(*args)
                when :cookie then response.set_cookie(*args)
                else raise ArgumentError, "sesam: #{kind} is no write"
                end
            end

            def written(kind, *args)
                @writes << [kind, *args].freeze
                nil
            end
        end
    end
end
