# frozen_string_literal: true

module Sesam
    module Sinatra
        # Single-use tokens (Tokens) as the application uses them: a
        # one-shot link, which signs its user in once, and a token of
        # the application's own purpose (a new mail address confirmed by
        # a link mailed to it), which it spends in its own route. Only
        # the application's code makes one, never a route of sesam's and
        # never recovery, which mails only invitations: a sign-in mailed
        # on request would make a mailbox a silent credential. Spent
        # once (Spent, in memory: a restart within a token's lifetime
        # opens a spent one again, which is why they are short), and
        # withdrawn when the user's sessions are ended. Failed spends are
        # counted by address, as invitations' lookups are.
        #
        # A one-shot link, spent at POST /session/link (open: OPEN),
        # gives a session marked "link" and by whom (Session::MARKED),
        # which changes no way in; the user is told (sesam_notify,
        # :link).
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
                    tokens_given!.link_for(user_named!(name), by:)
                end

                # A token for the application's `purpose` (a word:
                # "email"), naming `name` and carrying `data` (the
                # address to confirm), lasting `seconds` (at most
                # Tokens::LONGEST, a day).
                def sesam_token(purpose, name, data: "", seconds: 3600)
                    tokens_given!.tokens.issue(own(purpose), user_named!(name),
                                               data:, seconds:)
                end

                # The token for `purpose` spent (Tokens::Token: name,
                # issued, data), once; 404 link_closed for one used,
                # lapsed, withdrawn or another purpose's.
                def sesam_spend!(purpose, token)
                    lookup_throttled!
                    found = sesam.session&.tokens&.redeem(own(purpose), token)
                    spent = found && open?(found) &&
                            sesam.tokens.spend!("#{own(purpose)}:#{token}")
                    spent ? found : link_closed!
                end

                # The caller by their own proof (not the LAN, not a
                # session given on their behalf), given at most `within`
                # seconds ago when said: what a grave change asks for (a
                # new mail address, which can reset a password). 403
                # proof_required else; a key gives no moment, so it is
                # never fresh.
                def sesam_proof!(within: nil)
                    name = named!
                    return name unless within
                    issued = @caller.issued
                    fresh = issued && issued >= Stamp.ms(Time.now - within)
                    sesam_refuse(403, :proof_required) unless fresh
                    name
                end

                def link_spend
                    lookup_throttled!
                    held = linked or link_closed!
                    signed_in!(held.name, how: "link", by: held.by)
                    sesam_notify(held.name, :link)
                    answer({ name: held.name })
                end

                private

                # An application's purpose, apart from sesam's own ("link").
                def own(purpose)
                    unless Tokens::PURPOSE.match?(purpose.to_s) &&
                           !purpose.to_s.include?(".")
                        raise ArgumentError, "purpose: a word, no dot"
                    end
                    "app.#{purpose}"
                end

                def tokens_given!
                    sesam.session or
                        raise Sesam::Error, "sesam: no session to give tokens"
                end

                def user_named!(name)
                    sesam.with_users { it.named(name) } or
                        raise Users::Error.new(:user_unknown, name:)
                end

                # Given since its user's sessions were last ended.
                def open?(found)
                    sesam.with_users do |users|
                        users.session_valid?(found.name, found.issued)
                    end
                end

                # The link the body's token is, if open and not spent
                # before; spent from now on.
                def linked
                    held = sesam.session&.link_from(token) or return nil
                    held if open?(held) && sesam.tokens.spend!("link:#{token}")
                end

                def link_closed!
                    sesam.throttle.failed!(lookup_key)
                    sesam_refuse(404, :link_closed, "token")
                end
            end
        end
    end
end
