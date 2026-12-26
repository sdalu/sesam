# frozen_string_literal: true

module Sesam
    module Sinatra
        # The proofs a user gives beside a password (Settings#proofs: a
        # passkey, an app, a mailed code), asked alike as a sign-in's
        # second (Second) and at a confirmation (Proofs): whether one can
        # be given, and whether a body proves it.
        module ProofKinds
            # Where a confirmation's proofs are read in its body.
            CONFIRM_FIELDS = { "password" => "current",
                               "passkey" => "passkey",
                               "totp" => "totp",
                               "code" => "code" }.freeze

            # Where a sign-in's second proof is read in its body.
            SECOND_FIELDS = { "passkey" => "credential",
                              "totp" => "totp",
                              "code" => "code" }.freeze

            # What a mailed code is made for, by purpose: a sign-in's
            # code confirms nothing.
            CODE_WHY = { "second" => :sign_in, "confirm" => :confirm }.freeze

            private

            # Whether `name` can give `kind`, a proof offered: a
            # passkey or an app they set up; read in `store` where one
            # is held open, else in one opened for it.
            def proof_usable?(kind, name, store = nil)
                case kind
                when "passkey" then passkey_keys(store) { it.of(name).any? }
                when "totp" then !sesam_totps(store) { it.of(name) }.nil?
                else kind == "code"
                end
            end

            # Whether `given` (a body) proves `name` by `kind` (not a
            # password), read from its field for `purpose`: second (a
            # sign-in's, the device enough: SECOND_FIELDS) or confirm (a
            # passkey's user verified: CONFIRM_FIELDS); a mailed code
            # with the `sent` token naming it. In `store` where one is
            # held open.
            def proof_holds?(name, kind, given, purpose, store = nil)
                value = given[proof_field(kind, purpose)]
                case kind
                when "passkey"
                    sesam_passkey_holds?(name, value, purpose, store)
                when "totp" then sesam_totp_holds?(name, value, store)
                when "code"
                    sesam_code_holds?(name, value, given["sent"],
                                      CODE_WHY.fetch(purpose))
                else false
                end
            end

            def proof_field(kind, purpose)
                fields = purpose == "second" ? SECOND_FIELDS : CONFIRM_FIELDS
                fields[kind]
            end
        end

        # Who the caller is by their own proof, for what only they may
        # do: a user (#named!), recently signed in (#sesam_proof!), or
        # confirmed for a change of a way in (#sesam_confirm!), which a
        # password change and a passkey's are too. One rule, so that a
        # session or a key left somewhere is never enough to move the
        # account's way back in elsewhere.
        module Proofs
            include ProofKinds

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
            # counted as a second's; either counted by the caller's
            # credential too (Throttled#confirm_limit). None held: a
            # proof of the last `within` seconds where "fresh" is among
            # them (#sesam_proof!, `within` bounding nothing else), else 403
            # confirmation_required, saying by what, uncounted. The LAN
            # and a marked session are refused (#named!), as is a caller
            # nothing can confirm (proof_required).
            def sesam_confirm!(given, by: nil, within: sesam.fresh_for)
                unless given.is_a?(Hash)
                    raise TypeError, "sesam_confirm!: the request's body, " \
                                     "a Hash, not #{given.class}"
                end
                name = named!
                sesam.store { confirmed!(it, name, given, by:, within:) }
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

            # What confirming the caller takes, in `store` (held open by
            # the caller, which every check here reads: a store that is a
            # lock is taken once): the kinds any one of which does, in
            # order, among what they can give (#confirm_usable), as `by`
            # says or the application (sesam_confirm_by); [] where nothing
            # can (the LAN, a marked session, a key with nothing beside
            # it).
            def confirmation(store, by = nil)
                usable = confirm_usable(store)
                asked = by || sesam_confirm_by(who, usable)
                Array(asked).map(&:to_s) & usable
            end

            # What the caller can confirm by: their password where they
            # have one and passwords are accepted (a password no page
            # offers is not asked for); a proof offered (Settings#proofs)
            # they can give; "fresh", a recent sign-in of their own, where
            # their session gives a moment (a key gives none).
            def confirm_usable(store)
                return [] unless @caller&.verdict == :credential
                return [] if @caller.marked?
                kinds = password_usable?(store) ? ["password"] : []
                offered = sesam.proofs.select do |kind|
                    proof_usable?(kind, who, store)
                end
                kinds.concat(offered)
                kinds << "fresh" if @caller.issued
                kinds
            end

            def password_usable?(store)
                sesam.accept.include?("password") &&
                    sesam.users_in(store).password?(who)
            end

            # `name` confirmed (#sesam_confirm!), in `store`, held open
            # (a password change's, before its transaction). With no
            # password to give, a fresh proof instead: a password set
            # gives the session again, newly stamped, and a stale one
            # held by someone else must not come out of it as a fresh
            # proof. A proof not given is no guess: it is not counted, so
            # a page that forgot it spends no try.
            def confirmed!(store, name, given, by: nil, within: sesam.fresh_for)
                kinds = confirmation(store, by)
                sesam_refuse(403, :proof_required) if kinds.empty?
                kind = kinds.find { !given[CONFIRM_FIELDS[it]].nil? }
                return confirmed_by!(store, name, kind, given) if kind
                return sesam_proof!(within:) if kinds.include?("fresh")
                field = kinds == ["password"] ? "current" : nil
                sesam_refuse(403, :confirmation_required, field,
                             by: kinds.join(" "))
            end

            # `name` confirmed by `kind`, as `given` holds it, in `store`.
            def confirmed_by!(store, name, kind, given)
                return confirmed_by_password!(store, name, given) if
                    kind == "password"
                held = second_counted(name, by_name: false,
                                            also: confirm_limit(name)) do
                    proof_holds?(name, kind, given, "confirm", store)
                end
                return confirm_forgotten!(name) if held
                sesam_refuse(403, :second_refused)
            end

            def confirmed_by_password!(store, name, given)
                users = sesam.users_in(store)
                matched = sign_in_counted(name, confirm_limit(name)) do
                    users.password_match?(name, current_given!(given))
                end
                return confirm_forgotten!(name) if matched
                sesam_refuse(403, :current_password_refused)
            end

            # A right proof at a confirmation: the credential's failures
            # forgotten (only its owner gives one, so a slip before it
            # locks nothing), and the name's here, as a sign-in's are.
            def confirm_forgotten!(name)
                confirm_limit(name).each_key { sesam.throttle.clear!(it) }
                tries_forgotten!(name)
                sesam_second_forgotten!(name)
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
