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
                cookie = cookie_of(session, identity, by)
                caller = caller_of(identity, by)
                given = -> { given!(session, cookie, caller) }
                store { @output.committed(it, &given) }
            end

            private

            def cookie_of(session, identity, by)
                session.cookie_for(identity.name, settings.cookie_path,
                                   gens: identity.gens, now: identity.at,
                                   how: identity.how, by:,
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
            def given!(session, cookie, caller)
                @output.cookie(session.cookie, cookie)
                @caller = caller
            end

            # The caller a session given `identity` makes.
            def caller_of(identity, by)
                Access::Caller.new(
                    verdict: :credential, name: identity.name,
                    user: identity.name, how: identity.how, by:,
                    issued: Stamp.ms(identity.at), gens: identity.gens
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
