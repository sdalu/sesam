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
            # Where a confirmation's proofs are read in its body.
            CONFIRM_FIELDS = { "password" => "current",
                               "passkey" => "passkey",
                               "totp" => "totp" }.freeze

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
            # change is, by one of the proofs `by` names (#confirmation:
            # what the application asks, sesam_confirm_by unless said),
            # read from `given` (the request's body, a Hash) under sesam's
            # names (CONFIRM_FIELDS). The first of those it holds is
            # checked: a wrong password is current_password_refused,
            # counted as a sign-in's; another wrong proof second_refused,
            # counted as a second's. None held: a proof of the last
            # `within` seconds where "fresh" is among them (#sesam_proof!,
            # `within` bounding nothing else), else 403
            # confirmation_required, saying by what, uncounted. The LAN
            # and a marked session are refused (#named!), as is a caller
            # nothing can confirm (proof_required).
            def sesam_confirm!(given, by: nil, within: sesam.fresh_for)
                unless given.is_a?(Hash)
                    raise TypeError, "sesam_confirm!: the request's body, " \
                                     "a Hash, not #{given.class}"
                end
                name = named!
                sesam.with_users { confirmed!(it, name, given, by:, within:) }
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
            # the kinds any one of which does, in order, among what they
            # can give (#confirm_usable), as `by` says or the application
            # (sesam_confirm_by); [] where nothing can (the LAN, a marked
            # session, a key with nothing beside it).
            def confirmation(users, by = nil)
                usable = confirm_usable(users)
                asked = by || sesam_confirm_by(who, usable)
                Array(asked).map(&:to_s) & usable
            end

            # What the caller can confirm by: their password where they
            # have one and passwords are accepted (a password no page
            # offers is not asked for); a proof offered (Settings#proofs)
            # they can give; "fresh", a recent sign-in of their own, where
            # their session gives a moment (a key gives none).
            def confirm_usable(users)
                return [] unless @caller&.verdict == :credential
                return [] if @caller.marked?
                kinds = password_usable?(users) ? ["password"] : []
                kinds.concat(sesam.proofs.select { proof_usable?(it, who) })
                kinds << "fresh" if @caller.issued
                kinds
            end

            def password_usable?(users)
                sesam.accept.include?("password") && users.password?(who)
            end

            # Whether `name` can give `kind`, a proof offered: a
            # passkey or an app they set up.
            def proof_usable?(kind, name)
                case kind
                when "passkey" then passkey_keys { it.of(name).any? }
                when "totp" then !sesam_totps { it.of(name) }.nil?
                else false
                end
            end

            # Whether `value` proves `name` by `kind` (not a password),
            # for `purpose`: second (a sign-in's, the device enough) or
            # confirm (a passkey's user verified).
            def proof_holds?(name, kind, value, purpose)
                case kind
                when "passkey" then passkey_holds?(name, value, purpose)
                when "totp" then sesam_totp_holds?(name, value)
                else false
                end
            end

            # `name` confirmed (#sesam_confirm!), in the store of `users`
            # (a password change's, before its transaction). With no
            # password to give, a fresh proof instead: a password set
            # gives the session again, newly stamped, and a stale one
            # held by someone else must not come out of it as a fresh
            # proof. A proof not given is no guess: it is not counted, so
            # a page that forgot it spends no try.
            def confirmed!(users, name, given, by: nil, within: sesam.fresh_for)
                kinds = confirmation(users, by)
                sesam_refuse(403, :proof_required) if kinds.empty?
                kind = kinds.find { !given[CONFIRM_FIELDS[it]].nil? }
                return confirmed_by!(users, name, kind, given) if kind
                return sesam_proof!(within:) if kinds.include?("fresh")
                field = kinds == ["password"] ? "current" : nil
                sesam_refuse(403, :confirmation_required, field,
                             by: kinds.join(" "))
            end

            # `name` confirmed by `kind`, as `given` holds it.
            def confirmed_by!(users, name, kind, given)
                return confirmed_by_password!(users, name, given) if
                    kind == "password"
                sesam_second_throttled!(name)
                held = given[CONFIRM_FIELDS[kind]]
                return sesam_second_forgotten!(name) if
                    proof_holds?(name, kind, held, "confirm")
                sesam_second_failed!(name)
            end

            def confirmed_by_password!(users, name, given)
                sign_in_throttled!(name)
                current = current_given!(given)
                return tries_forgotten!(name) if
                    users.password_match?(name, current)
                sign_in_failed!(name, :current_password_refused)
            end

            # Whether `credential` is an assertion of a passkey of `name`'s,
            # over the challenge their `purpose` ceremony was given; for a
            # confirmation, the authenticator having verified its user:
            # the device alone is what a browser left open already is.
            def passkey_holds?(name, credential, purpose)
                return false unless credential.is_a?(Hash)
                challenge = recalled!(purpose, name)
                passkey_keys do |keys|
                    passkey!.authenticate!(
                        credential, challenge, keys,
                        user_verification: purpose == "confirm"
                    )
                end == name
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
