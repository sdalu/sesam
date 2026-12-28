# frozen_string_literal: true

module Sesam
    module Web
        # A refusal decided by a route, raised rather than halted: an
        # exception rolls back the transaction it crosses (an invitation
        # stays open), where a framework's halt, a throw, would commit
        # it. No framework's error class: the front catches it before
        # its framework's own handling of an exception (a server error
        # to Sinatra, its exception page in development) and answers it
        # as sesam's refusal (Request#refusal), its status #status.
        # What it says is a Message: its code and values for a page that
        # translates, its message the English.
        class Refused < StandardError
            attr_reader :status, :said, :field

            def initialize(status, said, field = nil)
                unless said.is_a?(Message)
                    raise TypeError, "a refusal says a Sesam::Message, " \
                                     "not a #{said.class}"
                end
                super(said.to_s)
                @status = status
                @said   = said
                @field  = field&.to_s
            end

            def code = @said.code
            def values = @said.values
        end
    end
end
