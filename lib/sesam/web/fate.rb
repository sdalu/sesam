# frozen_string_literal: true

module Sesam
    module Web
        # What follows from a write of an Output's, besides the answer: a
        # callable run once it is `sent` (Output#applied!), and one once it
        # is `dropped`, never both. A sign-in's cookie has one where
        # sessions are kept in the store (Signing): the session it
        # replaces ends as it is sent, and its own row goes if it is not,
        # so that a request failing after a sign-in leaves the browser as
        # it was. A failure there is said, never raised: the answer is
        # made, or replaced, already.
        Fate = Data.define(:sent, :dropped) do
            # `said` (:sent, :dropped) of each of `writes` that has a fate.
            def self.of(writes, said)
                writes.each { it.fate&.met(said) }
            end

            def met(said)
                public_send(said).call
            rescue StandardError => e
                warn "sesam: a session #{said} failed: #{Sesam.failure(e)}"
            end
        end
    end
end
