# frozen_string_literal: true

module Sesam
    module Web
        # What an Output keeps of its request's one dispatch (Output's):
        # whether it ended (#ended!); the refusal it answered, for the
        # front's outermost layer to answer as made (#refusal!,
        # #restored); the bodies sesam discards, each closed once
        # (#closed!); and the answer an application's dispatch ends
        # with (#over).
        module Dispatching
            # The statuses Rack allows no entity header on, and those
            # headers.
            BARE = ::Rack::Utils::STATUS_WITH_NO_ENTITY_BODY
            ENTITY = [::Rack::CONTENT_TYPE, ::Rack::CONTENT_LENGTH].freeze

            # The application's `answer` (a Rack triplet) with the
            # request's writes over it (Output#applied!), a status over
            # its own. Its headers are copied before anything is
            # written: a Hash the application keeps and answers again,
            # or froze, stays as it was, no caller's cookie in it. At a
            # status Rack allows no entity header on (1xx, 204, 304) it
            # is left none: a Content-Type written over a 304 would
            # make it invalid.
            def over(answer)
                status, headers, body = answer
                headers = headers.dup
                status = applied!(headers) || status
                ENTITY.each { headers.delete(it) } if BARE.key?(status.to_i)
                [status, headers, body]
            end

            # `body`, a Rack body sesam discards, closed, as Rack asks of
            # whoever drops one, and once: a body closed already is not
            # again. A Refused its close raises is AnswerError: a refusal
            # is decided before the answer is made, and none answers in
            # place of the one being made.
            def closed!(body)
                closed = @closed ||= {}.compare_by_identity
                return if !body.respond_to?(:close) || closed.key?(body)
                closed[body] = true
                body.close
                nil
            rescue Refused => e
                raise close_refused(e)
            end

            # The AnswerError of `refused`, a Refused a body's close
            # raised (#closed!, or a framework closing one it discards:
            # Sinatra's 204).
            def close_refused(refused)
                AnswerError.new("sesam: a body's close refused " \
                                "(#{refused.code}): a refusal is raised " \
                                "before the answer is made")
            end

            # `refused`, a refusal's answer whole (Request#refused), kept
            # as made for the front's outermost layer to answer in place
            # of what a middleware between made of it (#refusal), a copy
            # of it returned: no middleware's write, Cache-Control:
            # public over no-store, reaches a refusal.
            def refusal!(refused)
                @refusal = refused
                self.refused
            end

            # A copy of the refusal kept (#refusal!), nil if none, which
            # stays kept: what a layer answers in place of what a step
            # past the refusal made of it (Roda's after hooks).
            def refused
                return unless @refusal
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
            # made, in its place, `answer`'s body closed (#closed!).
            def restored(answer)
                kept = refusal or return answer
                closed!(answer[2])
                kept
            end

            # The request's dispatch ended, its front's: its Api is not
            # used past it (Request#live!).
            def ended! = @ended = true

            # Whether the request's dispatch ended (#ended!).
            def ended? = @ended || false

            private

            # `value` (a header's, or a body) copied, each String in it.
            def copied(value)
                case value
                when Array then value.map { copied(it) }
                when String then value.dup
                else value
                end
            end
        end

        # What a request of sesam's writes of its answer (Request#output),
        # kept apart from any framework's response: each write in the
        # order it was made, a status, headers (a later one replacing an
        # earlier of the same name), a cookie (its own Set-Cookie line,
        # a cookie set twice sent twice), and the body answered. The
        # answer of one of sesam's routes is made of it whole (#answer); for
        # the application's own route, the front writes what is pending to
        # its own response (#applied!), taking it once, so that no write
        # reaches it twice. A refusal's answer is an Output of its own,
        # made of the writes it owns alone (#owned!, Request#refused),
        # and an answer an exception replaced carries none (#dropped!).
        class Output
            include Dispatching

            # One write: its kind (:status, :headers, :cookie), what it
            # was given, whether a refusal owns it, none yet claiming it
            # (#owned!), and its place (#mark) among the request's
            # writes and those waiting for a commit (#committed).
            Write = Data.define(:kind, :args, :kept, :place)

            # What every answer of sesam's routes says of caching.
            NO_STORE = %w[cache-control no-store].freeze

            # The header each cookie written is a line of.
            SET_COOKIE = "set-cookie"

            # The body answered (Request#run, Request#refused); nil before.
            attr_accessor :body

            # `writes`: those it starts with (a refusal's own: #owned!).
            def initialize(writes = [])
                @writes = writes.dup
                @made = (@writes.map(&:place).max || -1) + 1
            end

            # The block's value, no write made meanwhile: one raises
            # AnswerError naming `who` (a renderer, which renders the
            # answer and writes none of it).
            def sealed(who)
                held = @sealed
                @sealed = who
                yield
            ensure
                @sealed = held
            end

            # Nothing, where a write of `kind` may be made now;
            # AnswerError naming who sealed it else (#sealed). Asked
            # where a write is scheduled too (a sign-in's cookie, which
            # waits for the commit of a transaction open around a
            # renderer, made once it was unsealed).
            def writable!(kind)
                return unless @sealed
                raise AnswerError, "sesam: #{@sealed} writes to the " \
                                   "answer (#{kind}): a renderer " \
                                   "returns its media type and body"
            end

            # The answer's status, `code`.
            def status(code) = written(:status, code)

            # `given` (a Hash of names to values) among the headers.
            def headers(given) = written(:headers, given)

            # The cookie `name` set to `value` (a Hash, Rack's: value,
            # path, expires...), a Set-Cookie line of its own.
            def cookie(name, value) = written(:cookie, name, value)

            # The same, a write the refusal that follows owns (#owned!):
            # the gate's WWW-Authenticate, the limits' Retry-After, a
            # ceremony's cookie dropped.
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

            # The last status written and not applied yet, nil if none.
            def status_written
                @writes.reverse_each.find { it.kind == :status }&.args&.first
            end

            # How many writes are pending, those waiting for a commit
            # (#committed) among them.
            def pending = @writes.size + (@awaited&.size || 0)

            # Where the next write takes its place, a write or one
            # waiting for a commit (#committed) alike, in one sequence:
            # the mark #undone! takes the later ones back to.
            def mark = @made

            # The writes made since `mark` (#mark) taken back unwritten:
            # those of a step of the application's that raised, which
            # reach no answer, those waiting for a commit (#committed)
            # among them; none made before it, either kind.
            def undone!(mark)
                @writes.reject! { it.place >= mark }
                @awaited&.reject! { it.place >= mark }
                nil
            end

            # A write waiting for the commit of a store's transaction
            # (#committed): the store, the block making it, and its
            # place (#mark).
            Awaited = Data.define(:store, :write, :place)

            # The block (making writes of this Output's: a sign-in's
            # cookie) run once `store`'s transaction commits
            # (Store#after_commit: at once outside one), or where the
            # answer is made while that transaction is still open around
            # it (#settled!: an application's transaction around the
            # request, which commits once the answer is made), once
            # either way; never where the transaction or the savepoint
            # it was asked in rolled back before the answer is made
            # (Store#after_rollback). One rolled back after the answer
            # was made (the transaction around the request) cannot be
            # taken back: the cookie went with the answer.
            def committed(store, &write)
                awaited = Awaited.new(store:, write:, place: placed)
                (@awaited ||= []) << awaited
                store.after_rollback { @awaited&.delete(awaited) }
                store.after_commit do
                    write.call if @awaited&.delete(awaited)
                end
            end

            # The writes a refusal owns (#kept_headers, #kept_cookie) that
            # none claimed yet, claimed: the refusal raised next carries
            # them (Refused#owned), and no later one does. They stay
            # pending, as any write, for an answer made past a refusal
            # the application rescued.
            def owned!
                owned = @writes.select(&:kept)
                @writes = @writes.map { it.kept ? it.with(kept: false) : it }
                owned
            end

            # Every write taken back unwritten: the answer they were made
            # for was replaced, by an exception that left the front's
            # dispatch, and no answer made in its place (a middleware's
            # 500) carries one.
            def dropped!
                @writes = []
                @awaited = nil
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
                settled!
                taken = @writes.freeze
                @writes = []
                taken.reduce(nil) do |status, write|
                    write!(headers, status, write.kind, *write.args)
                end
            end

            private

            # The writes waiting for a commit (#committed) made where
            # their store's transaction is still open as the answer is
            # made, around it; none where it, or the savepoint they were
            # asked in, rolled back (#committed took them). None waits
            # past the answer.
            def settled!
                awaited = @awaited or return
                @awaited = nil
                awaited.each { it.write.call if it.store.in_transaction? }
            end

            # One write (#applied!) made to `headers`; the status written,
            # `status` (the one before) else. A header's name is written
            # lowercase, as Rack asks: a plain Hash (Roda's, an answer a
            # route halted with) keeps a name as given (the limits'
            # Retry-After).
            def write!(headers, status, kind, *args)
                case kind
                when :status then return args.first
                when :headers then lowercase!(headers, *args)
                when :cookie then cookie!(headers, *args)
                else raise ArgumentError, "sesam: #{kind} is no write"
                end
                status
            end

            # `given` (a Hash of names to values) among `headers`, each
            # name lowercase.
            def lowercase!(headers, given)
                given.each { |name, value| headers[name.to_s.downcase] = value }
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

            def written(kind, *args, kept: false)
                writable!(kind)
                @writes << Write.new(kind:, args: args.freeze, kept:,
                                     place: placed)
                nil
            end

            # The place (#mark) of the write made now, the next one's
            # taken.
            def placed
                place = @made
                @made += 1
                place
            end
        end
    end
end
