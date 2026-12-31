# frozen_string_literal: true

module Sesam
    module Web
        # A browser given its session (Request's): the user the name
        # finds, the cookie under their generations, and the caller
        # the request now has, once the store keeps what gave them.
        module Signing
            # The browser signed in as `name`: a session (the name, signed;
            # no secret in it) scoped to the cookie path; 404 where there is no
            # session to give. `how` says how (Proofs::HOWS): an
            # application giving one on a user's behalf says "link" or
            # "as", and `by` whom, which marks it (Session::MARKED).
            def sign_in(name, how:, by: nil)
                settings.session or refuse(404, :sign_in_off)
                signed_in(kept(name, how), by:)
            end

            # The browser signed in as `identity` (Identity), under the
            # generations it carries, as its proof read them: never read
            # again, so that a reset since gives a session already ended.
            # A renderer's is AnswerError (Output#writable!) as it is
            # asked, not once a commit made it. The cookie waits for the
            # commit of the store's transaction (Output#committed): one
            # still open around the answer as it is made (an
            # application's transaction around the request) gives it to
            # that answer, one rolled back none.
            def signed_in(identity, by: nil)
                @output.writable!(:cookie)
                session = settings.session or refuse(404, :sign_in_off)
                id, fate = row_to_come(session)
                cookie = cookie_of(session, identity, by, id)
                caller = caller_of(identity, by, id)
                given = -> { given!(cookie, caller, fate) }
                store do |held|
                    kept!(held, identity, by, id, cookie) if id
                    @output.committed(held, fate:, &given)
                end
            end

            # This browser's session cookie dropped, where sessions are
            # given, and the row of the session it held.
            def signed_out
                session = settings.session or return
                held = row_offered(session)
                with_users { it.session_ended!(held) } if held
                @output.cookie(session.cookie,
                               session.forget(settings.cookie_path))
            end

            private

            # The session's row (Users#session_kept), in `store`, with
            # what the store keeps or not of what gave it.
            def kept!(store, identity, by, id, cookie)
                settings.users_in(store).session_kept(
                    identity, id:, by:, agent: http.user_agent,
                              expires: identity.at + cookie[:max_age]
                )
            end

            # The id of the row of the session about to be given, and what
            # follows from its cookie; neither where none is kept. Sent,
            # the sessions this browser no longer holds end, the one it
            # came with and any given earlier in this request; not sent,
            # its own row goes, nobody holding it.
            def row_to_come(session)
                return unless settings.own_sessions?
                before = [row_offered(session), *@given_rows].compact
                id = Store.random_id
                (@given_rows ||= []) << id
                [id, Fate.new(sent: -> { rows_ended(before) },
                              dropped: -> { rows_ended([id]) })]
            end

            def rows_ended(ids)
                return if ids.empty?
                with_users { |users| ids.each { users.session_ended!(it) } }
            end

            # The id of the row the request's own cookie names, whether it
            # is still there or not; nil where none is kept.
            def row_offered(session)
                return unless settings.own_sessions?
                session.held_from(env, settings.cookie_path)&.id
            end

            def cookie_of(session, identity, by, id)
                session.cookie_for(identity.name, settings.cookie_path,
                                   gens: identity.gens, now: identity.at,
                                   how: identity.how, by:, id:,
                                   giver: giver(identity, by))
            end

            # The generations of the user `by` names, for a session they
            # act as another by, which ends with theirs (Session::Held);
            # nil for one given otherwise, or by who is no user. The
            # caller's as they were let in by: read again, theirs would
            # be those after what ended their sessions meanwhile.
            def giver(identity, by)
                return unless identity.how == "as"
                held = @caller&.gens
                return held if held && @caller.user.casecmp?(by.to_s)
                with_users { it.gens(by) }
            end

            # The cookie set and the caller signed in, once the store
            # keeps what gave them (Output#committed): a transaction of
            # the application's that rolls back gives no session.
            def given!(cookie, caller, fate)
                @output.cookie(settings.session.cookie, cookie, fate:)
                @caller = caller
                @given = true
            end

            # The caller a session given `identity` makes.
            def caller_of(identity, by, id)
                Access::Caller.new(
                    verdict: :credential, name: identity.name,
                    user: identity.name, how: identity.how, by:,
                    issued: Stamp.ms(identity.at), gens: identity.gens,
                    session: id
                )
            end

            # The identity of the user `name` finds, as the store keeps
            # their name (Users#identity, whatever its case), now;
            # Users::Error user_unknown for none, user_locked for one
            # locked: a session is never given under a second spelling,
            # to nobody, nor in the name of one kept out.
            def kept(name, how)
                with_users do |users|
                    users.identity(name, how:) or
                        raise Users::Error.new(:user_locked,
                                               name: users.found!(name))
                end
            end
        end
    end
end
