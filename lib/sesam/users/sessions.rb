# frozen_string_literal: true

module Sesam
    class Users
        # The sessions a user holds, one row each (Users), where the
        # application has them listed (Settings#own_sessions?): a cookie
        # then counts while its row is there (Credential), so that one
        # session is ended alone, and a sign-out ends the copies of its
        # cookie with it. Their generations end them all the same
        # (#end_sessions!, #end_given!), rows or not.
        module Sessions
            # How long the browser's own name for itself is kept, in
            # code points: what a varchar(255) holds.
            AGENT = 255

            # A session as kept: its id, whose, how it was given and by
            # whom (Session::Held), the browser's name for itself (nil
            # for none said), when it was given, last seen
            # (#session_seen!) and lapses.
            Kept = Data.define(:id, :user, :how, :by, :agent, :created_at,
                               :seen_at, :expires_at)

            # The session given `identity` (Identity) kept as `said`: its
            # `id`, when it `expires`, `by:` whom it was given and the
            # `agent:` it was given to; the one its browser held before
            # (`instead`, an id) gone: its cookie is replaced. The rows
            # lapsed go too, anyone's. Nothing for a user gone meanwhile,
            # whom the cookie does not admit either.
            def session_kept(identity, instead: nil, **said)
                @store.transaction do
                    held = row_held(identity.name)
                    session_ended!(instead) if instead
                    next unless held
                    @store.delete_before(:user_sessions, :expires_at,
                                         Stamp.ms(identity.at))
                    @store.insert(:user_sessions, session_of(identity, **said))
                end
            end

            # The sessions `name` holds, oldest first: those that would
            # be let in at `now`, whatever rows are left of others.
            def sessions_of(name, now: Time.now)
                gens = gens(found!(name))
                @store.all(:user_sessions, order: %i[created_at id],
                                           user: found!(name))
                      .select { live?(it, gens, now) }.map { kept_session(it) }
            end

            # The row of `name`'s session `id`, nil for none: read by the
            # gate at each request, which writes nothing after it.
            def session_row(name, id)
                @store.first(:user_sessions, id:, user: name)
            end

            # The session `id` ended, whoever's: how many (0 or 1).
            def session_ended!(id) = @store.delete(:user_sessions, id:)

            # The session of `row` (#session_row) seen at `now`, where
            # nobody said so since the row was read.
            def session_seen!(row, now: Time.now)
                @store.update(:user_sessions, { seen_at: Stamp.ms(now) },
                              id: row[:id], seen_at: row[:seen_at])
            end

            private

            # The row of a session given `identity`.
            def session_of(identity, id:, expires:, by: nil, agent: nil)
                at = Stamp.ms(identity.at)
                { id:, user: identity.name, how: identity.how, given_by: by,
                  agent: agent_of(agent), sessions_gen: identity.gens.sessions,
                  given_gen: identity.gens.given, created_at: at,
                  seen_at: at, expires_at: Stamp.ms(expires) }
            end

            def live?(row, gens, now)
                row[:expires_at] > Stamp.ms(now) &&
                    row[:sessions_gen] == gens.sessions &&
                    (!Session::MARKED.include?(row[:how]) ||
                     row[:given_gen] == gens.given)
            end

            def kept_session(row)
                kept = row.slice(:id, :user, :how, :agent, :created_at,
                                 :seen_at, :expires_at)
                Kept.new(**Stamp.times(kept, :created_at, :seen_at,
                                       :expires_at), by: row[:given_by])
            end

            def agent_of(given)
                text = Label.text(given)[0, AGENT].strip
                text unless text.empty?
            end
        end
    end
end
