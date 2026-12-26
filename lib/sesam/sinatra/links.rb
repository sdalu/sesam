# frozen_string_literal: true

module Sesam
    module Sinatra
        # One-shot links: a token the application's own code makes for a
        # user (sesam_link), never a route and never recovery, which
        # mails only invitations: a mailed sign-in would make a mailbox a
        # silent credential. Spent once, within Session::LINK_FOR, at
        # POST /session/link, for a session marked "link" and by whom
        # (Session::MARKED), which changes no way in; the user is told
        # (sesam_notify, :link). Signed, not stored: what is spent is
        # remembered in memory (Spent), so a restart within the window
        # would open a spent link again, which is why it lasts minutes.
        # A link counts as given at its moment: ending the user's
        # sessions withdraws it. Open to all (OPEN); lookups that fail
        # are counted by address, as invitations' are.
        module Links
            def self.registered(app)
                app.helpers Helpers
                app.post("/session/link") { link_spend }
            end

            # What the route above calls, and what the application calls.
            module Helpers
                # A one-shot link's token for `name`, given by `by` (the
                # application's name for who gives it, by default the
                # caller): the application carries it after the # of a
                # link to its page, which posts it. Users::Error for no
                # such user; Sesam::Error where sessions are not given.
                def sesam_link(name, by: who)
                    session = sesam.session or
                        raise Sesam::Error, "sesam_link: no session to give"
                    sesam.with_users do |users|
                        name = users.named(name) or
                            raise Users::Error.new(:user_unknown, name:)
                    end
                    session.link_for(name, by:)
                end

                def link_spend
                    lookup_throttled!
                    held = linked or link_closed!
                    signed_in!(held.name, how: "link", by: held.by)
                    sesam_notify(held.name, :link)
                    answer({ name: held.name })
                end

                private

                # The link the body's token is, if open: signed, not
                # lapsed, its user's sessions not ended since, and not
                # spent before; spent from now on.
                def linked
                    held = sesam.session&.link_from(token) or return nil
                    open = sesam.with_users do |users|
                        users.session_valid?(held.name, held.issued)
                    end
                    held if open && sesam.links.spend!(token)
                end

                def link_closed!
                    sesam.throttle.failed!(lookup_key)
                    sesam_refuse(404, :link_closed, "token")
                end
            end
        end
    end
end
