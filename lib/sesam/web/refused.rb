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
            # The error of `what` (an application class, a front)
            # dispatched again (Dispatched#front!, #instance!).
            def self.again(what)
                new("sesam: #{what} was dispatched again: a request is " \
                    "dispatched once, through one front")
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
