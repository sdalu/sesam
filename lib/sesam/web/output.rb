# frozen_string_literal: true

module Sesam
    module Web
        # What a request of sesam's writes of its answer (Request#output),
        # kept apart from any framework's response: each write in the
        # order it was made, a status, headers (a later one replacing an
        # earlier of the same name), a cookie (its own Set-Cookie line,
        # a cookie set twice sent twice), and the body answered. The
        # front the request runs under writes what is pending to its own
        # response (SinatraExtension.applied!), taking it once
        # (#taken!), so that no write reaches it twice.
        class Output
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

            # The writes not taken yet, in the order made, each its kind
            # (:status, :headers, :cookie) then its arguments; none are
            # left pending.
            def taken!
                taken = @writes.freeze
                @writes = []
                taken
            end

            private

            def written(kind, *args)
                @writes << [kind, *args].freeze
                nil
            end
        end
    end
end
