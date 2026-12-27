# frozen_string_literal: true

module Sesam
    module Web
        # A browser given its session (Request's): the user the name
        # finds, the cookie under their generations, and the caller
        # the request now has, once the store keeps what gave them.
        module Signing
            # The browser signed in as `name`: a session (the name, signed;
            # no secret in it) scoped to the mount; 404 where there is no
            # session to give. `how` says how (Proofs::HOWS): an
            # application giving one on a user's behalf says "link" or
            # "as", and `by` whom, which marks it (Session::MARKED).
            def sign_in(name, how:, by: nil)
                session = settings.session or refuse(404, :sign_in_off)
                name = kept(name)
                now = Time.now
                cookie = cookie_of(session, name, how:, by:, now:)
                caller = Access::Caller.new(verdict: :credential, name:,
                                            user: name, how:, by:,
                                            issued: Stamp.ms(now))
                store { it.after_commit { given!(session, cookie, caller) } }
            end

            private

            # The cookie set and the caller signed in, once the store
            # keeps what gave them (Store#after_commit): a transaction of
            # the application's that rolls back gives no session.
            def given!(session, cookie, caller)
                @app.response.set_cookie(session.cookie, cookie)
                @caller = caller
            end

            # The user `name` finds, as the store keeps their name
            # (Users#named, whatever its case); Users::Error
            # user_unknown for none: a session is never given under a
            # second spelling, nor to nobody.
            def kept(name)
                settings.with_users { it.named(name) } or
                    raise Users::Error.new(:user_unknown, name: name.to_s)
            end

            # `name`'s session cookie, given under their generations as
            # they are now (Users#gens).
            def cookie_of(session, name, now:, **marked)
                gens = settings.with_users { it.gens(name) }
                session.cookie_for(name, settings.mount, gens:, now:, **marked)
            end
        end
    end
end
