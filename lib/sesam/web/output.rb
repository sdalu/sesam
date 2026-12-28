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
        # its own response (#applied!), taking it once, so that no write
        # reaches it twice. A refusal answers none but the writes it owns
        # (#refused!: those made `kept`), and an answer an exception
        # replaced none at all (#dropped!).
        class Output
            # One write: its kind (:status, :headers, :cookie), what it
            # was given, and whether a refusal keeps it (#refused!).
            Write = Data.define(:kind, :args, :kept)

            # What every answer of sesam's routes says of caching.
            NO_STORE = %w[cache-control no-store].freeze

            # The header each cookie written is a line of.
            SET_COOKIE = "set-cookie"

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

            # The same, a write a refusal owns, which it keeps
            # (#refused!): the gate's WWW-Authenticate, the limits'
            # Retry-After, a ceremony's cookie dropped.
            def kept_headers(given) = written(:headers, given, kept: true)

            def kept_cookie(name, value)
                written(:cookie, name, value, kept: true)
            end

            # The answer of one of sesam's routes whole, as
            # Endpoint#call answers it ([status, headers, body]): the
            # writes applied (#applied!) in the order made, a cookie set
            # twice its own Set-Cookie line each time, then the body's
            # Content-Length, then `Cache-Control: no-store` over any
            # other, so that no cache on the way, nor the browser's,
            # keeps what a sign-in, a session or a refusal answers.
            # `head`: the answer to a HEAD, its GET's headers with no
            # body.
            def answer(head: false)
                response = ::Rack::Response.new
                written = applied!(response.headers)
                response.status = written if written
                response.write(@body.to_s)
                status, headers, body = response.finish
                headers.delete(NO_STORE.first)
                headers.store(*NO_STORE)
                [status, headers, head ? [] : body]
            end

            # A refusal's answer whole (#answer), kept as made for the
            # front's outermost layer to answer in place of what a
            # middleware between made of it (#refusal), a copy of it
            # returned: no middleware's write, Cache-Control: public
            # over no-store, reaches a refusal.
            def refusal!(head: false)
                @refusal = answer(head:)
                status, headers, body = @refusal
                copy = headers.to_h { |name, value| [name, copied(value)] }
                [status, copy, copied(body)]
            end

            # The refusal kept (#refusal!) taken, nil if none: answered
            # once, by the outermost layer that asks.
            def refusal
                kept = @refusal
                @refusal = nil
                kept
            end

            # `answer` (what a middleware made of the dispatch's answer),
            # but for a refusal the dispatch kept (#refusal!): that one as
            # made, in its place, `answer`'s body closed, as Rack asks of
            # whoever drops one.
            def restored(answer)
                kept = refusal or return answer
                answer[2].close if answer[2].respond_to?(:close)
                kept
            end

            # How many writes are pending: the mark #undone! takes the
            # later ones back to.
            def pending = @writes.size

            # The writes made since `mark` (#pending) taken back
            # unwritten: those of a step of the application's that
            # raised, which reach no answer.
            def undone!(mark)
                @writes = @writes.take(mark)
                nil
            end

            # A refusal's answer at `code`: every write it does not own
            # (#kept_headers, #kept_cookie) taken back unwritten, whenever
            # it was made, before the refusal or past it, then its
            # status: a refusal's answer is sesam's whole, and sets no
            # cookie of a sign-in the application made, nor any header
            # of its.
            def refused!(code)
                @writes = @writes.select(&:kept)
                status(code)
            end

            # Every write taken back unwritten: the answer they were made
            # for was replaced, by an exception that left the front's
            # dispatch, and no answer made in its place (a middleware's
            # 500) carries one.
            def dropped!
                @writes = []
                nil
            end

            # The writes not applied yet, applied to `headers` (a Rack
            # answer's: a Hash, or a ::Rack::Response's headers) in the
            # order made, none left pending: headers replacing their own
            # names, a cookie its own Set-Cookie line. It returns the
            # last status written, nil if none, for the front to set as
            # its framework sets one: #answer and every front write an
            # Output by this one method, so that no two write it apart.
            def applied!(headers)
                taken = @writes.freeze
                @writes = []
                taken.reduce(nil) do |status, write|
                    write!(headers, status, write.kind, *write.args)
                end
            end

            private

            # One write (#applied!) made to `headers`; the status written,
            # `status` (the one before) else.
            def write!(headers, status, kind, *args)
                case kind
                when :status then return args.first
                when :headers then headers.merge!(*args)
                when :cookie then cookie!(headers, *args)
                else raise ArgumentError, "sesam: #{kind} is no write"
                end
                status
            end

            # The cookie `name` set to `value` among `headers`, a
            # Set-Cookie list already there copied first: Rack appends
            # to the list in place, and one the application keeps (a
            # list it reuses, or froze) would hand the cookie to the
            # next caller, or raise.
            def cookie!(headers, name, value)
                list = headers[SET_COOKIE]
                headers[SET_COOKIE] = list.dup if list.is_a?(Array)
                ::Rack::Utils.set_cookie_header!(headers, name, value)
            end

            # `value` (a header's, or a body) copied, each String in it.
            def copied(value)
                case value
                when Array then value.map { copied(it) }
                when String then value.dup
                else value
                end
            end

            def written(kind, *args, kept: false)
                @writes << Write.new(kind:, args: args.freeze, kept:)
                nil
            end
        end
    end
end
