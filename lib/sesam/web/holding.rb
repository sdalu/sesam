# frozen_string_literal: true

require "English"

module Sesam
    module Web
        # The store as a request holds it (Request's): entered once a
        # request, the one open already yielded to whoever asks again
        # (a store that is a lock is taken once), and never a change of
        # sesam's inside a transaction the caller opened; and the
        # application's code run in it, which returns its value
        # (#returned).
        module Holding
            # The block given the store: the one this request holds open
            # where it holds one (a store that is a lock is taken once),
            # else one opened for it.
            def store
                return yield @opened if @opened
                settings.store do |opened|
                    @opened = opened
                    yield opened
                ensure
                    @opened = nil
                end
            end

            # The generations the Change running holds, by its user's
            # name (as it compared them, before its own renewal of their
            # ways): what a token spent inside it is checked against
            # (Tokens#read); {} outside one.
            def held = @held || {}

            # The block run as `change`, of `name` holding `gens`.
            def holding(change, name, gens)
                before = [@held, @changing]
                @held = { name => gens }
                @changing = change
                yield
            ensure
                @held, @changing = before
            end

            # `data` told to the Change whose block runs (Change#tell),
            # for the notice told once it is kept; Sesam::Error outside
            # such a block, or in that of a change of no kind,
            # which tells no notice to carry it.
            def tell(**data)
                return @changing.tell(**data) if @changing&.kind
                raise Sesam::Error, "sesam: tell is called in the " \
                                    "block of confirm! or " \
                                    "spend!, either given kind:"
            end

            # Users, given to the block, in the request's store.
            def with_users = store { yield settings.users_in(it) }

            # The block given the store, for a confirmation's spends and
            # a Change: never in a transaction the caller opened,
            # Sesam::Error there. What they give beyond the store (a
            # cookie, a notice) waits for the commit (Store#after_commit),
            # but a refused proof spends what it spends alone
            # (Proof#refused) as the refusal leaves, which the caller's
            # rollback would undo, and a change the application rolls
            # back is told only by the outermost transaction (409
            # change_refused).
            def changing
                store do |opened|
                    if opened.in_transaction?
                        raise Sesam::Error, "sesam: a change inside a " \
                                            "caller's transaction"
                    end
                    yield opened
                end
            end

            # The block's value: code of the application's (`what`: a
            # change's block, a hook), which returns it. One left by a
            # throw (a framework's halt or redirect), a return or a
            # break is Sesam::Error saying `instead`, raised in its
            # place, so that the transaction around it keeps nothing:
            # a store keeps one a throw leaves, where the rest of the
            # change (the links withdrawn, changed, the notice) would
            # not have run. An exception is its own (a direct child of
            # Exception, no error, told by $! having moved), and a
            # thread being killed is left to end.
            def returned(what, instead = AFTER)
                standing = $ERROR_INFO
                value = yield
                ended = true
                value
            rescue StandardError, ScriptError
                ended = true
                raise
            ensure
                left!(what, instead) unless ended || raised?(standing)
            end

            # What a change's block does in place of a halt.
            AFTER = "do it after the call, refuse with sesam.refuse"

            # What a hook does in place of one.
            RETURN = "return its value, refuse with ctx.api.refuse"

            private

            def left!(what, instead)
                raise Sesam::Error, "sesam: #{what} left by a halt or a " \
                                    "redirect: #{instead}"
            end

            # Whether an exception is ending the block (`standing`, the
            # $! before it, moved), or this thread being killed.
            def raised?(standing)
                !$ERROR_INFO.equal?(standing) ||
                    Thread.current.status == "aborting"
            end
        end
    end
end
