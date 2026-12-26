# frozen_string_literal: true

module Sesam
    module Web
        # Single-use tokens (Sesam::Tokens) as the application uses
        # them: a one-shot link, which signs its user in once, and a token of
        # the application's own purpose (a new mail address confirmed by
        # a link mailed to it), which it spends in its own route. Only
        # the application's code makes one, never a route of sesam's and
        # never recovery, which mails only invitations: a sign-in mailed
        # on request would make a mailbox a silent credential. Spent
        # once (Spent, in the store until it lapses: every process
        # sees it, and a restart reopens none), and
        # withdrawn when the user's sessions are ended. Failed spends are
        # counted by address, as invitations' lookups are.
        #
        # A one-shot link, spent at POST /session/link (open to all),
        # gives a session marked "link" and by whom (Session::MARKED),
        # which changes no way in; the user is told (sesam_notify,
        # :link).
        class LinkRoutes < Part
            ROUTES = [Route.open_to_all(:post, "/session/link",
                                        :link_spend)].freeze

            def link_spend
                held = part(InviteRoutes).lookup_counted { linked } or
                    token_closed!
                sesam_request.signed_in!(held.name, how: "link",
                                                    by: held.by)
                sesam_notify(held.name, :link)
                answer({ name: held.name })
            end

            # A one-shot link's token for `name`, given by `by` (the
            # application's name for who gives it, by default the
            # caller): the application carries it after the # of a
            # link to its page, which posts it. Users::Error for no
            # such user; Sesam::Error where sessions are not given.
            def link_issued(name, by:)
                tokens_given!.link_for(user_named!(name), by:)
            end

            # A token for the application's `purpose` (a word:
            # "email"), naming `name` and carrying `data` (the
            # address to confirm), lasting `seconds` (at most
            # Sesam::Tokens::LONGEST, a day).
            def token_issued(purpose, name, data:, seconds:)
                tokens_given!.tokens.issue(own(purpose), user_named!(name),
                                           data:, seconds:)
            end

            # The token for `purpose` spent (Sesam::Tokens::Token: name,
            # issued, data), once; 404 token_closed for one used,
            # lapsed, withdrawn or another purpose's.
            def token_spent!(purpose, token)
                found = part(InviteRoutes).lookup_counted do
                    spendable(own(purpose), token)
                end
                found || token_closed!
            end

            private

            # An application's purpose, apart from sesam's own ("link").
            def own(purpose)
                unless Sesam::Tokens::PURPOSE.match?(purpose.to_s) &&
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

            # Given since its user's sessions were last ended, and
            # since what was given on their behalf was.
            def open?(found)
                sesam.with_users do |users|
                    users.given_valid?(found.name, found.issued)
                end
            end

            # The token for `purpose` (the full one, "app.email"), if
            # open and not spent before; spent from now on.
            def spendable(purpose, token)
                found = sesam.session&.tokens&.redeem(purpose, token)
                found if found && open?(found) &&
                         spend_once!("#{purpose}:#{token}", Tokens::LONGEST)
            end

            # The link the body's token is, if open and not spent
            # before; spent from now on.
            def linked
                token = part(InviteRoutes).token
                held = sesam.session&.link_from(token) or return nil
                spent = open?(held) &&
                        spend_once!("link:#{token}", Tokens::LONGEST)
                held if spent
            end

            def token_closed!
                sesam_request.refuse(404, :token_closed, "token")
            end
        end
    end
end
