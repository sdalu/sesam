# frozen_string_literal: true

module Sesam
    class Session
        # A session as the cookie holds it: whose, when it was given, in
        # milliseconds (what fresh_for reads), how (Session.how?), by whom, for
        # a marked one (the application's name for who gave it), the
        # user's sessions and given generations it was given under
        # (Users#gens), and for one acting as them ("as") given by a
        # user, that one's sessions generation (`giver`), nil else: it
        # ends with theirs (Credential); and the `id` of its row, where
        # sessions are kept in the store (Users::Sessions), nil else.
        Held = Data.define(:name, :issued, :how, :by, :sessions, :given,
                           :giver, :id) do
            # The session the cookie's six fields say (Session#held_from),
            # nil for a how unknown, no generations or a moment that is no
            # number.
            def self.read(fields)
                name, issued, sessions, given, said, by = fields
                how, giver = said.split(".", 2)
                issued, id = issued.split(".", 2)
                return unless Session.how?(how) && !sessions.empty? &&
                              !given.empty?
                new(name:, issued: Integer(issued), how:, giver:, id:,
                    by: by.empty? ? nil : by, sessions:, given:)
            rescue ArgumentError, TypeError
                nil
            end

            def marked? = MARKED.include?(how)

            # The proofs given, first then second: [] for a marked one.
            def proofs = Session.proofs_of(how)
        end
    end
end
