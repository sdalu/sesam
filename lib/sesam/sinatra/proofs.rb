# frozen_string_literal: true

module Sesam
    module Sinatra
        # Who the caller is by their own proof, for what only they may
        # do: a user (#named!), recently signed in (#sesam_proof!), or
        # confirmed for a change of a way in (#sesam_confirm!), which a
        # password change and a passkey's are too. One rule, so that a
        # session or a key left somewhere is never enough to move the
        # account's way back in elsewhere.
        module Proofs
            # The caller by their own proof (not the LAN, not a
            # session given on their behalf), given at most `within`
            # seconds ago (Settings#fresh_for unless said). 403
            # proof_required else; a key gives no moment, so it is
            # never fresh. Not enough for a change of a way in, where
            # a password is asked of whoever has one (#sesam_confirm!).
            def sesam_proof!(within: sesam.fresh_for)
                name = named!
                issued = @caller.issued
                fresh = issued && issued >= Stamp.ms(Time.now - within)
                sesam_refuse(403, :proof_required) unless fresh
                name
            end

            # The caller's name, confirmed for a sensitive change (a new
            # mail address, which can reset a password) as a password
            # change is, by what `given` (the request's body, a Hash)
            # holds, read under sesam's own names. Its `current`, the
            # caller's password, where #confirmation says "password"
            # (403 confirmation_required, uncounted, where none is
            # given; current_password_refused, counted as a sign-in's,
            # for a wrong one); a proof of the last `within` seconds
            # else (#sesam_proof!), `within` bounding nothing else. The
            # LAN and a marked session are refused (#named!).
            def sesam_confirm!(given, within: sesam.fresh_for)
                unless given.is_a?(Hash)
                    raise TypeError, "sesam_confirm!: the request's body, " \
                                     "a Hash, not #{given.class}"
                end
                name = named!
                sesam.with_users { confirmed!(it, name, given, within:) }
                name
            end

            private

            # A user, not the LAN: a password and a passkey belong to
            # one. To change one (`proof`), by their own proof: a
            # session given on their behalf (a link, someone acting as
            # them) reads them but changes neither. A route the gate
            # was not run for has no caller: no user either.
            def named!(proof: true)
                credential = @caller&.verdict == :credential
                sesam_refuse(403, :user_required) unless credential
                proved = !(proof && @caller.marked?)
                sesam_refuse(403, :proof_required) unless proved
                who
            end

            # What confirming the caller takes, in `users` (their store):
            # "password" (the current one given) for a user who has one
            # where passwords are accepted; "fresh" (signed in within
            # fresh_for, else again) for another's own session; nil
            # where nothing can (the LAN, a marked session, a key with
            # no password beside it, which gives no moment). A password
            # no page offers (passwords off) is not asked for.
            def confirmation(users)
                return unless @caller&.verdict == :credential
                return if @caller.marked?
                if sesam.accept.include?("password") && users.password?(who)
                    return "password"
                end
                "fresh" if @caller.issued
            end

            # `name` confirmed (#sesam_confirm!), in the store of `users`
            # (a password change's, before its transaction). With no
            # password to give, a fresh proof instead: a password set
            # gives the session again, newly stamped, and a stale one
            # held by someone else must not come out of it as a fresh
            # proof. A password not given is no guess: it is not
            # counted, so a page that forgot it spends no try.
            def confirmed!(users, name, given, within: sesam.fresh_for)
                return sesam_proof!(within:) unless
                    confirmation(users) == "password"
                sign_in_throttled!(name)
                current = current_given!(given)
                return tries_forgotten!(name) if
                    users.password_match?(name, current)
                sign_in_failed!(name, :current_password_refused)
            end

            # The password `given` holds, text; 403 confirmation_required
            # (saying by what) else.
            def current_given!(given)
                current = given["current"]
                return current if current.is_a?(String)
                sesam_refuse(403, :confirmation_required, "current",
                             by: "password")
            end
        end
    end
end
