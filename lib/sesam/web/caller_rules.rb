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
            # was not run for has no caller: no user either. A caller a
            # change of their own left with no credential (#renewed!)
            # is answered as the gate answers one with none.
            def user!(proof: true)
                part(Gate).refused! if @caller&.refused?
                refuse(403, :user_required) unless credential?
                refuse(403, :proof_required) if proof && @caller.marked?
                who
            end

            # A user changing a way in (a password, a passkey, an app, a
            # key): by a session of their own (#user!, and its `proof`),
            # never a key, 403 session_required else: a key left in a
            # script must not move the account's way back in.
            def session_user!(proof: true)
                user!(proof:).tap { refuse(403, :session_required) if key? }
            end

            # 409 change_conflict where the caller's user, in `store`, is
            # no longer as their credential was checked (Caller#gens):
            # replaced, or reset since, they are not who was proved.
            def held!(store)
                gens = @caller&.gens or return
                return if settings.users_in(store).gens(@caller.user) == gens
                refuse(409, :change_conflict)
            end

            # The caller's generations, `gens` (nil for a user gone),
            # where a change of their own was kept (Change#commit) after
            # their credential was checked: as that change left them, so
            # a later change of the same request is guarded against what
            # it left, never refused as a conflict with it. Where the
            # change ended the credential itself (their sessions ended,
            # the user removed), the caller is who the gate finds now
            # (Access#caller_for): on the LAN, admitted as it; else
            # refused, which a later rule answers as the gate's 401
            # (#user!).
            def renewed!(name, gens)
                return unless @caller&.gens && @caller.user == name
                @caller = if holds?(gens) then @caller.with(gens:)
                          else settings.access.caller_for(env)
                          end
            end

            # Whether the caller's credential is seen to hold by their
            # user's generations `gens` alone, as Credential#valid rules: a
            # session given under their sessions generation, and their
            # given one for a session given on their behalf. Never a key,
            # which may be gone, nor a session acting as them ("as"),
            # which its giver's own ending ends: the gate alone tells, by
            # the request's own cookie, so not of a session this request
            # gave (@given). One with a row holds while it is there.
            def holds?(gens)
                return false if gens.nil? || !told? || !row_there?
                held = @caller.gens
                gens.sessions == held.sessions &&
                    (!@caller.marked? || gens.given == held.given)
            end

            # Whether the generations tell of the caller's credential.
            def told? = !key? && (@caller.how != "as" || @given == true)

            def row_there?
                id = @caller.session or return true
                with_users { !it.session_row(@caller.user, id).nil? }
            end

            # Whether the caller came by a key.
            def key? = @caller&.how == "key"

            # The caller by their own proof (not the LAN, not a
            # session given on their behalf), given at most `within`
            # seconds ago (Settings#fresh_for unless said, at most the
            # session's lifetime: #within!). 403
            # proof_required else; a key gives no moment, so it is
            # never fresh. Not enough for a change of a way in, where
            # a password is asked of whoever has one (#confirm!).
            def fresh!(within: settings.fresh_for)
                within!(within)
                name = user!
                issued = @caller.issued
                fresh = issued && issued >= Stamp.ms(Time.now - within)
                refuse(403, :proof_required) unless fresh
                name
            end

            # A route's freshness, `within` seconds, checked as
            # fresh_for is (Settings#fresh!): a whole number more than
            # 0, none or less leaving no session fresh, and past the
            # session's lifetime bounding nothing; a programming error
            # (ArgumentError) else. Without a session there is no
            # moment to bound, and fresh_for is nil.
            def within!(within)
                lifetime = settings.session&.lifetime
                return if within.nil? && lifetime.nil?
                whole_seconds!(within)
                return unless lifetime && within > lifetime
                raise ArgumentError, "within: at most the session's " \
                                     "lifetime (#{lifetime})"
            end

            def whole_seconds!(within)
                return if within.is_a?(Integer) && within.positive?
                raise ArgumentError, "within: seconds, a whole number " \
                                     "more than 0, not #{within.inspect}"
            end
        end
    end
end
