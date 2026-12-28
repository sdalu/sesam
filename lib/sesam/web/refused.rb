# frozen_string_literal: true

module Sesam
    module Web
        # What sesam raises for an answer the application's code makes it
        # unable to make, a programming error, never a refusal: a
        # renderer writing to the answer it renders (its Context's api:
        # a sign-in, a cookie), a refusal raised while rendering a
        # refusal, or by the close of a body sesam discards. It is no
        # Refused, so that no front answers it as one: it leaves the
        # front as any exception does, none of the request's writes with
        # it.
        class AnswerError < Sesam::Error
            # The error of `what` (an application class) dispatched again
            # once its request was (Output#again!, Roda's
            # Answers.again!).
            def self.again(what)
                new("sesam: #{what} was dispatched again once its request " \
                    "was: a request is dispatched once")
            end
        end

        # A refusal decided by a route, raised rather than halted: an
        # exception rolls back the transaction it crosses (an invitation
        # stays open), where a framework's halt, a throw, would commit
        # it. No framework's error class: the front catches it before
        # its framework's own handling of an exception (a server error
        # to Sinatra, its exception page in development) and answers it
        # as sesam's refusal (Request#refused), its status #status.
        # What it says is a Message: its code and values for a page that
        # translates, its message the English. It carries the writes it
        # owns (#owned: the gate's WWW-Authenticate, the limits'
        # Retry-After, a ceremony's cookie dropped; Output#owned!), which
        # its answer alone carries (Request#refused), wherever it is
        # raised and whatever is taken back on its way (a filter's
        # writes); nil where whoever raised it took none, its answer then
        # taking those the request holds unclaimed.
        class Refused < StandardError
            # Where the answers that are refusals (Request#refused) are
            # marked in a request's env, by their body, compared by
            # identity: a dispatch of the same Request around a nested
            # one (Sinatra's call(env) from a route) answers one its
            # route returns as it is, none of its own writes on it; a
            # front around another tells the other's by FRONTED. Made by
            # each front as it takes the request in (#answers!), so that
            # a copy of the env a middleware passes on shares it.
            ANSWERS = "sesam.refused"

            # The marks of `env` (ANSWERS), made where none are.
            def self.answers!(env) = env[ANSWERS] ||= {}.compare_by_identity

            # `answer` (a Rack triplet), marked in `env` as a refusal's;
            # itself.
            def self.answered(env, answer)
                answers!(env)[answer[2]] = true
                answer
            end

            # Whether `answer` is a refusal's a front marked in `env`.
            def self.answer?(env, answer)
                env[ANSWERS]&.key?(answer[2]) || false
            end

            # Where the last refusal a Request answered (Request#refused)
            # is kept in its env, with that Request, as made: a front
            # around another (an application mounting one behind a sesam
            # of its own) answers the refusal the one within made as it
            # was made, whatever a body wrapper between the two
            # (Rack::CommonLogger, Rack::Lint, a HEAD's) or the outer
            # application's steps (an after filter's cache policy) made
            # of it. Each front taking the request in takes the mark
            # away first (#unfronted!), so that a refusal made before it
            # (an application Rack::Cascade tried first) is no answer of
            # what it calls.
            FRONTED = "sesam.fronted"

            # `answer`, a refusal `request` answered, marked in `env`
            # (FRONTED), a copy of it kept; itself.
            def self.fronted!(env, request, answer)
                env[FRONTED] = [request, copy(answer)]
                answer
            end

            # A copy of the refusal a front within made (#fronted!): one
            # another Request than `request` answered since its front
            # took the request in; nil for none.
            def self.fronted(env, request)
                by, answer = env[FRONTED]
                copy(answer) unless by.nil? || by.equal?(request)
            end

            # The mark of FRONTED taken away, as a front takes the
            # request in.
            def self.unfronted!(env) = env.delete(FRONTED)

            # `value` (a Rack triplet, or a part of one) copied, each
            # String, Array and Hash in it.
            def self.copy(value)
                case value
                when Array then value.map { copy(it) }
                when Hash then value.to_h { |name, item| [name, copy(item)] }
                when String then value.dup
                else value
                end
            end

            attr_reader :status, :said, :field, :owned

            def initialize(status, said, field = nil, owned: nil)
                unless said.is_a?(Message)
                    raise TypeError, "a refusal says a Sesam::Message, " \
                                     "not a #{said.class}"
                end
                super(said.to_s)
                @status = status
                @said   = said
                @field  = field&.to_s
                @owned  = owned&.freeze
            end

            # `more` (writes a refusal owns, Output#owned!) owned too:
            # those of its own cleanup, made once it was raised (a
            # ceremony spent alone, its cookie dropped). Where it owns
            # none of its own (nil), its answer takes them unclaimed.
            def owning!(more)
                @owned = [*@owned, *more].freeze if @owned
                nil
            end

            def code = @said.code
            def values = @said.values
        end
    end
end
