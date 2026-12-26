# frozen_string_literal: true

module Sesam
    module Web
        # How a browser becomes a user: who it is now (GET /session), a
        # password, a passkey (Passkeys), and signing out; an invitation
        # (Invitations) sets a password or registers a passkey and signs
        # no one in.
        #
        # Failures are counted (Limits); what was wrong is never said.
        # A password set or changed ends the user's other sessions
        # (Users#end_sessions!).
        module Sessions
            def self.registered(app)
                app.helpers Helpers
                app.get("/session") { whoami }
                app.post("/session/password") { password_sign_in }
                app.put("/session/password") { password_change }
                app.delete("/session") { sign_out }
            end

            # What the routes above call.
            module Helpers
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
                        sign_in: sesam.accept.sign_in
                    )
                    answer(profiled(asking.caller.user, said))
                end

                # Signed in under the name as kept, whatever case it was
                # typed in.
                def password_sign_in
                    passwords!
                    typed = sesam_request.body["name"].to_s
                    password_checked!(typed)
                    name = sesam.with_users { it.named(typed) }
                    sesam_signed_in_or_second!(name, "password")
                end

                # Its own password, the current one given when there is
                # one: a session left open somewhere must not be enough to
                # take the account. Its other sessions end; this browser's
                # is given again, as it was given (a passkey's stays one).
                # A key gets none: a key is given no session, and one given
                # here would skip any second proof the user set up.
                def password_change
                    passwords!
                    name = sesam_request.user!
                    changed_password(name, new_password)
                    admitted = sesam_request.caller
                    if admitted.how != "key"
                        sesam_request.signed_in!(name, how: admitted.renewed)
                    end
                    sesam_notify(name, :password)
                    answer({ name: })
                end

                # The session dropped (HttpOnly: the page cannot). A LAN
                # browser stays admitted, the network being its credential.
                def sign_out
                    sesam_request.read_caller
                    session = sesam.session
                    if session
                        response.set_cookie(session.cookie,
                                            session.forget(sesam.mount))
                    end
                    answer({ signed_out: true })
                end

                private

                # `name`'s password, as the body gives it, or 403, counted;
                # their failures forgotten once it matches.
                def password_checked!(name)
                    given = sesam_request.body["password"]
                    matched = limits.sign_in_counted(name) do
                        sesam.with_users { it.password_match?(name, given) }
                    end
                    sesam_request.refuse(403, :sign_in_refused) unless matched
                    limits.tries_forgotten!(name)
                end

                # 404 where passwords are not accepted.
                def passwords!
                    return if sesam.accept.include?("password")
                    sesam_request.refuse(404, :passwords_off)
                end

                def token = sesam_request.body["token"].to_s

                # 422 for a password Password.refusal refuses.
                def password_acceptable!(password)
                    refusal = Password.refusal(password)
                    refuse(422, refusal, "password") if refusal
                end

                # The password the body gives, text; 422 else.
                def new_password
                    password = sesam_request.body["password"]
                    return password if password.is_a?(String)
                    sesam_request.refuse(422, :password_missing, "password")
                end

                # What sesam says (`ours`), the application's profile of
                # `name` beside it. A profile naming one of sesam's keys
                # (a display name as `name`) would speak for sesam: an
                # error, never an answer.
                def profiled(name, ours)
                    profile = sesam_profile(name).to_h
                    clash = profile.keys.map(&:to_sym) & ours.keys
                    return ours.merge(profile) if clash.empty?
                    raise Sesam::Error, "sesam_profile: #{clash.join(", ")} " \
                                        "is sesam's own key"
                end

                def confirm_by = sesam.store { confirm.confirmation(it) }

                def password_set?
                    return false unless sesam_request.credential?
                    sesam.with_users { it.password?(sesam_request.who) }
                end

                # The block's change to `name`'s way in, their sessions
                # ended unless `sessions` is false, told the application, in
                # one transaction (#sesam_changed_in).
                def reset!(store, users, name, sessions: true)
                    sesam_changed_in(store, name) do
                        yield
                        users.end_sessions!(name) if sessions
                    end
                end

                # The block's value, its change to `name`'s way in told the
                # application (sesam_changed) in one transaction of
                # `store`'s; 409 change_refused where the application rolled
                # it back, so that nothing is said done that was not kept.
                def sesam_changed_in(store, name)
                    kept = store.transaction do
                        result = yield
                        sesam_changed(name, store)
                        [result]
                    end
                    sesam_request.refuse(409, :change_refused) unless kept
                    kept.first
                end

                # Set after the current one is checked; one refused is a
                # 422 saying why, said first: a change that cannot be made
                # spends no proof.
                def changed_password(name, password)
                    password_acceptable!(password)
                    sesam.store do |store|
                        users = sesam.users_in(store)
                        confirm.confirmed!(store, name, sesam_request.body)
                        reset!(store, users, name) do
                            users.password!(name, password)
                        end
                    end
                rescue Users::Error => e
                    refuse(422, e.said, "password")
                end
            end
        end
    end
end
