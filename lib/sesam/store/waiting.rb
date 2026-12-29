# frozen_string_literal: true

module Sesam
    module Store
        # The blocks waiting for a transaction's end (after_commit,
        # after_rollback), as a store runs them once it has ended and
        # is let go of: each in its turn, whatever one before it raised,
        # the first failure raised once all have. The transaction is
        # kept, or is not, already; a block of the application's failing
        # must not take the cookie or the notice of a change with it. A
        # block left by a throw, or an exception that is no error (an
        # exit), ends them.
        class Waiting
            def initialize
                @blocks = []
                @failure = nil
            end

            def concat(blocks) = @blocks.concat(blocks)
            def push(block) = @blocks.push(block)

            # `block` run now, before the others (a savepoint's, as it
            # rolls back): its failure waits with them.
            def now(block)
                block.call
            rescue StandardError, ScriptError => e
                @failure ||= e
            end

            def run
                now(@blocks.shift) until @blocks.empty?
                raise @failure if @failure
            end
        end
    end
end
