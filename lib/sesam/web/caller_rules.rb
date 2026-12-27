# frozen_string_literal: true

module Sesam
    module Web
        # Who the admitted caller must be for a route (Request's): a
        # user by a credential, by their own proof, by a session, by a
        # recent proof; each refusing, through the Request, the caller
        # who is not.
        module CallerRules
            # Whether the caller came by a credential (a key, a session).
            def credential? = @caller&.verdict == :credential

            # A user, not the LAN: a password and a passkey belong to
            # one. To change one (`proof`), by their own proof: a
            # session given on their behalf (a link, someone acting as
            # them) reads them but changes neither. A route the gate
            # was not run for has no caller: no user either.
            def user!(proof: true)
                refuse(403, :user_required) unless credential?
                refuse(403, :proof_required) if proof && @caller.marked?
                who
            end

            # A user changing a way in (a password, a passkey, an app):
            # by a session of their own (#user!), never a key, 403
            # session_required else: a key left in a script must not
            # move the account's way back in.
            def session_user!
                user!.tap { refuse(403, :session_required) if key? }
            end

            # 409 change_conflict where the caller's user, in `store`, is
            # no longer as their credential was checked (Caller#gens):
            # replaced, or reset since, they are not who was proved.
            def held!(store)
                gens = @caller&.gens or return
                return if settings.users_in(store).gens(@caller.user) == gens
                refuse(409, :change_conflict)
            end

            # The caller's generations, `gens`, where a change of their
            # own was kept (Change#commit) after their credential was
            # checked: renewed by that change, so a later change of the
            # same request is guarded against what it left, never
            # refused as a conflict with it.
            def renewed!(name, gens)
                return unless @caller&.gens && @caller.user == name
                @caller = @caller.with(gens:)
            end

            # Whether the caller came by a key.
            def key? = @caller&.how == "key"

            # The caller by their own proof (not the LAN, not a
            # session given on their behalf), given at most `within`
            # seconds ago (Settings#fresh_for unless said). 403
            # proof_required else; a key gives no moment, so it is
            # never fresh. Not enough for a change of a way in, where
            # a password is asked of whoever has one (#confirm!).
            def fresh!(within: settings.fresh_for)
                name = user!
                issued = @caller.issued
                fresh = issued && issued >= Stamp.ms(Time.now - within)
                refuse(403, :proof_required) unless fresh
                name
            end
        end
    end
end
