# frozen_string_literal: true

module Sesam
    module Web
        # Single-use tokens (Sesam::Tokens) as the application uses
        # them: a one-shot link (the purpose "link"), which signs its
        # user in once, and a token of the application's own purpose
        # ("app.email": a new mail address confirmed by a link mailed
        # to it), which it spends in its own route. Only the
        # application's code makes one, never a route of sesam's and
        # never recovery, which mails only invitations: a sign-in mailed
        # on request would make a mailbox a silent credential. Spent
        # once in the store, and ended with the user's sessions or with
        # what was given on their behalf (bound to both generations:
        # Tokens::PURPOSES). Failed spends are counted by address, as
        # invitations' lookups are.
        #
        # A one-shot link, spent at POST /session/link (open to all),
        # gives a session marked "link" and by whom (Session::MARKED),
        # which changes no way in; the user is told (notify,
        # :link_spent).
        class LinkRoutes < Part
            ROUTES = [Route.open_to_all(:post, "/session/link",
                                        :link_spend)].freeze

            def link_spend
                found, identity = part(InviteRoutes).lookup_counted do
                    link_spent(part(InviteRoutes).token)
                end
                token_closed! unless found
                sesam_request.signed_in(identity, by: found.data)
                notify(found.user, :link_spent)
                answer({ name: found.user })
            end

            # A one-shot link's token for `name`, given by `by` (the
            # application's name for who gives it, by default the
            # caller, no spaces): the application carries it after the #
            # of a link to its page, which posts it. Users::Error for no
            # such user; Sesam::Error where sessions are not given.
            def link_issued(name, by:)
                if by.to_s.empty? || by.to_s.match?(/\s/)
                    raise ArgumentError, "by: who gives the link, no spaces"
                end
                issued("link", name, data: by.to_s)
            end

            # A token for the application's `purpose` (a word:
            # "email"), naming `name` and carrying `data` (the
            # address to confirm), lasting `seconds` (at most
            # Sesam::Tokens::LONGEST, a day).
            def token_issued(purpose, name, data:, seconds:)
                issued(own(purpose), name, data:, seconds:)
            end

            # The token for `purpose` spent (Sesam::Tokens::Token: user,
            # data, expires), once; 404 token_closed for one used,
            # lapsed, withdrawn or another purpose's. Given a block, the
            # block (given the store and the token) in the spend's
            # transaction: a block raising (a refusal) undoes the spend,
            # but in a transaction of the caller's, which keeps what was
            # written before the refusal where it commits.
            # Given `kind` (the application's own, as
            # Change.applications! takes it), both run as a Change of it
            # for the token's user (#changed_spent).
            def token_spent!(purpose, token, kind: nil, &)
                marked = Change.applications!(kind, by: "spend!")
                found = part(InviteRoutes).lookup_counted do
                    if marked then changed_spent(own(purpose), token, marked, &)
                    else spent(own(purpose), token, &)
                    end
                end
                found || token_closed!
            end

            private

            # An application's purpose, apart from sesam's own: "app."
            # and a word (Tokens::APP; ArgumentError else).
            def own(purpose)
                Tokens.purpose("app.#{purpose}").name
            end

            # A token for `purpose` naming the user `name` is kept as;
            # Users::Error for none, or one locked.
            # One for the caller is bound to the generations their
            # credential was checked with (and a confirmation held),
            # never read again: a reset in between leaves a token that
            # opens nothing. One for another user reads theirs.
            def issued(purpose, name, **)
                given = tokens or
                    raise Sesam::Error, "sesam: no session to give tokens"
                store do |store|
                    users = sesam.users_in(store)
                    user = users.found!(name)
                    raise Users::Error.new(:user_locked, name: user) if
                        users.locked?(user)
                    gens = own_gens(user)
                    given.issue(purpose, user, store:, gens:, **)
                end
            end

            # The caller's generations where `user` is the caller; nil
            # (read at issuance) else.
            def own_gens(user)
                caller = sesam_request.caller
                caller.gens if caller&.user == user
            end

            # The token for `purpose`, spent if open, and the block given
            # the store and it, in one transaction; nil else. In a
            # transaction of the caller's it is kept or undone with it.
            # One the block rolled back (store.rollback!) is 409
            # change_refused, as a change's is (Change#commit): the
            # token is open still.
            def spent(purpose, token, &block)
                store do |store|
                    found = nil
                    kept = store.transaction do
                        found = tokens&.spend!(purpose, token.to_s, store:)
                        applied(store, found, &block) if found && block
                        found
                    end
                    sesam_request.refuse(409, :change_refused) if found && !kept
                    kept
                end
            end

            # The block of spend!, given the store and the token spent,
            # which returns (Holding#returned).
            def applied(store, found)
                sesam_request.returned("the block of spend!") do
                    yield store, found
                end
            end

            # The token for `purpose`, spent if open, and the block, in
            # a Change of `kind` for its user (Change#commit): what the
            # change does with its kind (changed, the recovery
            # links withdrawn, notify once kept) is kept only with
            # the spend. The token read first names the user, and nil
            # where it opens nothing; one spent meanwhile is closed, the
            # change refused with nothing kept. A change refused as a
            # conflict where the token no longer opens (its user removed
            # since it was read, or it spent meanwhile) is nil too: the
            # token closed, as a spend without a change answers it.
            def changed_spent(purpose, token, kind, &)
                return nil unless (found = read_token(purpose, token))
                change(found.user, kind) do |_store, _change|
                    spent(purpose, token, &) || token_closed!
                end
            rescue Refused => e
                raise unless e.said.code == :change_conflict &&
                             !read_token(purpose, token)
            end

            # The token for `purpose`, read (Tokens#read): nil where it
            # opens nothing.
            def read_token(purpose, token)
                store { tokens&.read(purpose, token.to_s, store: it) }
            end

            # The link's token spent, and the identity of its user as
            # read in the spend's transaction; nil where it is not open,
            # or its user locked.
            def link_spent(token)
                store do |store|
                    store.transaction do
                        found = tokens&.spend!("link", token.to_s, store:)
                        users = sesam.users_in(store)
                        identity = found && users.identity(found.user,
                                                           how: "link")
                        identity && [found, identity]
                    end
                end
            end

            def token_closed!
                sesam_request.refuse(404, :token_closed, "token")
            end
        end
    end
end
