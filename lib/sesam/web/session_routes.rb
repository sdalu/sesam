# frozen_string_literal: true

module Sesam
    module Web
        # How a browser becomes a user: who it is now (GET /session), a
        # password, a passkey (PasskeyRoutes), and signing out, this
        # browser or everywhere; an invitation (InviteRoutes) sets a
        # password or registers a passkey and signs no one in. A
        # password as a proof is PasswordProof's.
        #
        # Failures are counted (Limits); what was wrong is never said.
        # A password set or changed ends the user's other sessions
        # (Users#end_sessions!).
        class SessionRoutes < Part
            include PasswordProof

            ROUTES = [Route.new(:get, "/session", :whoami),
                      Route.open_to_all(:post, "/session/password",
                                        :password_sign_in),
                      Route.new(:put, "/session/password", :password_change),
                      Route.open_to_all(:delete, "/session", :sign_out),
                      Route.new(:delete, "/sessions", :sessions_end)].freeze

            # Who the gate admitted, whether they have a password, what
            # confirming them takes (Confirm#confirmation: [] for
            # nothing that can), the origin passkeys are bound to (nil:
            # none here), which the page compares with its own, and
            # the browser's ways in.
            def whoami
                asking = sesam_request
                said = asking.came.merge(
                    password: password_set?, confirm: confirm_by,
                    origin: sesam.passkey&.origin,
                    sign_in: sesam.sign_in
                )
                answer(profiled(asking.caller.user, said))
            end

            # Signed in under the name as kept, whatever case it was
            # typed in, and the generations the password was checked
            # against.
            def password_sign_in
                passwords!
                identity = password_checked!(sesam_request.body["name"].to_s)
                part(SecondRoutes)
                    .signed_in_or_second!(identity, refused: :sign_in_refused)
            end

            # Its own password, the change confirmed as confirm!
            # says (Confirm#changed!: the current password, a passkey's
            # assertion, ...): a session left open somewhere must not be
            # enough to take the account. Its other sessions end; this browser's
            # is given again, as it was given (a passkey's stays one).
            # A key changes none (Request#session_user!).
            def password_change
                passwords!
                name = sesam_request.session_user!
                sesam_request.signed_in(changed_password(new_password))
                answer({ name: })
            end

            # The session dropped (HttpOnly: the page cannot). A LAN
            # browser stays admitted, the network being its credential.
            def sign_out
                cookie_dropped
                answer({ signed_out: true })
            end

            # Every session of the caller's ended, this one included
            # (Users#end_sessions!), confirmed as a change is: a stolen
            # cookie alone must not sign the real user out everywhere. A
            # key ends none (Request#session_user!). This browser's
            # cookie is dropped (#cookie_dropped).
            def sessions_end
                sesam_request.session_user!
                name = confirm.changed!(sesam_request.body,
                                        :sessions_ended) do |user, store|
                    sesam.users_in(store, guarded: true).end_sessions!(user)
                    user
                end
                cookie_dropped
                answer({ name: })
            end

            # 404 where passwords sign no one in (Settings#sign_in).
            def passwords!
                return if sesam.sign_in.include?("password")
                sesam_request.refuse(404, :password_off)
            end

            # The password the body gives, text; 422 else.
            def new_password
                password = sesam_request.body["password"]
                return password if password.is_a?(String)
                sesam_request.refuse(422, :password_missing, "password")
            end

            # sesam's own keys in what GET /session and an invitation's
            # check (InviteRoutes#said_of) answer, either's: a profile
            # names none of them on either route, so that one passing on
            # the first never fails the second.
            OWN = %i[name via how by password confirm origin sign_in
                     expires_at second].freeze

            # What sesam says (`ours`), the application's profile of
            # the user `name` beside it, none asked for nobody (nil: a
            # LAN address no user has). A profile naming one of sesam's
            # keys (OWN: a display name as `name`) would speak for
            # sesam: an error, never an answer.
            def profiled(name, ours)
                return ours unless name
                profile = hook(:profile, name).to_h
                clash = profile.keys.map(&:to_sym) & OWN
                return ours.merge(profile) if clash.empty?
                raise Sesam::Error, "profile: #{clash.join(", ")} " \
                                    "is sesam's own key"
            end

            # 422 saying why a password is refused (`said`, a Message).
            def password_refused!(said)
                sesam_request.refuse(422, said.code, "password", **said.values)
            end

            # 422 for `error`, a Users::Error of sesam's store operations
            # refusing a password; raised again for one the application's
            # own code raised (Request#theirs?), its failure, and for a
            # user removed meanwhile, no password of whose was refused
            # (Request#gone!).
            def users_refused!(error)
                raise error if sesam_request.theirs?(error) ||
                               error.said.code == :user_unknown
                password_refused!(error.said)
            end

            private

            # This browser's session cookie forgotten, where sessions are
            # given.
            def cookie_dropped
                session = sesam.session
                return unless session
                cookie(session.cookie, session.forget(sesam.cookie_path))
            end

            # `name`'s identity (Users#password_identity), the password
            # the body gives theirs, or 403, counted; their failures
            # forgotten once it matches.
            def password_checked!(name)
                given = sesam_request.body["password"]
                identity = limits.sign_in_counted(name) do
                    with_users { it.password_identity(name, given) }
                end
                sesam_request.refuse(403, :sign_in_refused) unless identity
                limits.tries_forgotten!(name)
                identity
            end

            # 422 for a password Password.refusal refuses.
            def password_acceptable!(password)
                refusal = Password.refusal(password)
                password_refused!(refusal) if refusal
            end

            # `name`'s password set, their sessions ended, and their
            # identity as that leaves it.
            def replaced(users, name, password, how, digest)
                users.password!(name, password, digest:)
                users.end_sessions!(name)
                users.identity(name, how:)
            end

            def confirm_by = store { confirm.confirmation(it) }

            def password_set?
                return false unless sesam_request.credential?
                with_users { it.password?(sesam_request.who) }
            end

            # Set after the current one is checked, and hashed only
            # then (Confirm#changed!'s prepare:); one refused is a
            # 422 saying why, said first: a change that cannot be made
            # spends no proof.
            # Confirmed and set in one Change (Confirm#changed!), the
            # user's sessions ended with it; the identity the browser's
            # session is given again under, as the change leaves it, as
            # it was given (Caller#how: a session's, a pair staying one).
            def changed_password(password)
                password_acceptable!(password)
                how = sesam_request.caller.how
                hashed = -> { Password.digest(password) }
                confirm.changed!(sesam_request.body, :password_set,
                                 prepare: hashed) do |name, store, digest|
                    replaced(sesam.users_in(store, guarded: true), name,
                             password, how, digest)
                end
            rescue Users::Error => e
                users_refused!(e)
            end
        end
    end
end
