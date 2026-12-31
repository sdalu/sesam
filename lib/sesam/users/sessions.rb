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
            # `agent:` it was given to; their rows lapsed gone. Nothing
            # for a user gone meanwhile, whom the cookie does not admit
            # either.
            def session_kept(identity, **said)
                @store.transaction do
                    held = row_held(identity.name) or next
                    now = Stamp.ms(identity.at)
                    rows_gone(rows_of(held[:name])
                              .select { it[:expires_at] <= now })
                    @store.insert(:user_sessions, session_of(identity, **said))
                end
            end

            # The sessions `name` holds, oldest first: those not lapsed
            # at `now` nor ended. One given before the settings' lifetime
            # was lowered is among them until it lapses, though the gate,
            # which alone knows the settings, refuses it.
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

            # Every session lapsed by `now` gone, anyone's: how many. A
            # sign-in takes its own user's alone, those of a user who
            # never comes back being an application's to sweep, once a day
            # say. One at a time, and outside any transaction (Error
            # inside one): holding several of others' rows, it and what
            # ends a user's could each wait for the other. All at once on
            # a JsonStore, locked whole, which writes its document anew
            # at each change. The block is called each time some went, so
            # that a caller knows it where a later one fails.
            def sessions_lapsed!(now: Time.now, &)
                if @store.in_transaction?
                    raise Sesam::Error, "sessions_lapsed!: outside any " \
                                        "transaction"
                end
                at = Stamp.ms(now)
                return lapsed_at_once(at, &) if @store.is_a?(JsonStore)
                lapsed_one_by_one(at, &)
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

            def lapsed_one_by_one(at)
                @store.all(:user_sessions).count do |row|
                    next if row[:expires_at] > at
                    next unless session_ended!(row[:id]).positive?
                    yield if block_given?
                    true
                end
            end

            # Those lapsed by `at`, whole milliseconds, gone in one write.
            def lapsed_at_once(at)
                gone = @store.delete_before(:user_sessions, :expires_at, at + 1)
                yield if gone.positive? && block_given?
                gone
            end

            # The row of a session given `identity`, `by` as its user's name
            # is kept where it is one's (#sessions_gone looks for it so).
            def session_of(identity, id:, expires:, by: nil, agent: nil)
                at = Stamp.ms(identity.at)
                by = named(by) || by
                { id:, user: identity.name, how: identity.how, given_by: by,
                  agent: agent_of(agent), sessions_gen: identity.gens.sessions,
                  given_gen: identity.gens.given, created_at: at,
                  seen_at: at, expires_at: Stamp.ms(expires) }
            end

            # Every session of `name`'s gone, those they act as another by
            # among them, which end with theirs.
            def sessions_gone(name)
                acting = @store.all(:user_sessions, how: "as", given_by: name)
                rows_gone(rows_of(name) | acting)
            end

            def rows_of(name) = @store.all(:user_sessions, user: name)

            # `rows` deleted one by one by their key, in its order: by
            # their user, a database would lock its index first and then
            # the rows, the other way round than a session ended alone
            # (#session_ended!); in two orders, two ending each other's
            # would; and each could wait for the other.
            def rows_gone(rows)
                rows.map { it[:id] }.sort.each { session_ended!(it) }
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
