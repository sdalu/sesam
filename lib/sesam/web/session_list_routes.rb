# frozen_string_literal: true

module Sesam
    module Web
        # The sessions a user holds (Users::Sessions), where the
        # application keeps them (Settings#own_sessions?): listed, and one
        # ended alone, by a session, as their keys are (KeyRoutes): one
        # given on their behalf reads them and ends none. Ended
        # confirmed, as signing out everywhere is: a stolen cookie must
        # not sign the real user out. Without that setting the paths are
        # the application's (Route#there?).
        class SessionListRoutes < Part
            ROUTES = [Route.new(:get, "/sessions", :sessions_read, false,
                                :own_sessions?),
                      Route.new(:delete, "/sessions/:id", :session_end,
                                false, :own_sessions?)].freeze

            def sessions_read
                name = sesam_request.session_user!(proof: false)
                answer(with_users { it.sessions_of(name) }.map { said(it) })
            end

            # Confirmed once the session is found: a change that cannot
            # be made spends no proof. The caller's own ended, its cookie
            # is dropped too.
            def session_end
                id = params["id"].to_s
                name = sesam_request.session_user!
                with_users { session_known!(it, name, id) }
                own = current?(id)
                ended(id)
                sesam_request.signed_out if own
                answer({ ended: id })
            end

            private

            # The caller's session `id` ended, in a Change of its own.
            def ended(id)
                confirm.changed!(sesam_request.body,
                                 :session_ended) do |name, store|
                    users = sesam.users_in(store, guarded: true)
                    users.session_ended!(session_known!(users, name, id).id)
                end
            end

            def current?(id) = sesam_request.caller.session == id

            # The one asking is seen now, whatever its row says yet
            # (Credential#seen).
            def said(kept)
                current = current?(kept.id)
                seen = current ? Time.now : kept.seen_at
                { id: kept.id, current:, how: kept.how,
                  by: kept.by, agent: kept.agent,
                  created_at: kept.created_at.xmlschema(3),
                  seen_at: seen.xmlschema(3),
                  expires_at: kept.expires_at.xmlschema(3) }
            end

            # `name`'s session `id`; 404 session_unknown for none of
            # theirs, another's said no differently.
            def session_known!(users, name, id)
                users.sessions_of(name).find { it.id == id } ||
                    sesam_request.refuse(404, :session_unknown, "id")
            end
        end
    end
end
