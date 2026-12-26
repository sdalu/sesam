# frozen_string_literal: true

module Sesam
    module Web
        # A user's authenticator app (TOTP, Sesam::Totp), where the
        # application offers it (Settings#proofs): enrolled by a code of
        # its own before anything is kept, removed, and checked as a
        # second proof or a confirmation (#sesam_totp_holds?). Enrolling
        # and removing are changes of a way in: confirmed
        # (sesam_confirm!). Named so that Web::Totp never hides the
        # core class inside Sesam::Web.
        module TimeCodes
            # How long a secret shown waits for its first code, seconds.
            ENROLLING = 600

            def self.registered(app)
                app.helpers Helpers
                app.get("/totp") { totp_read }
                app.post("/totp/secret") { totp_secret }
                app.post("/totp") { totp_enrol }
                app.delete("/totp") { totp_remove }
            end

            # What the routes above call.
            module Helpers
                def totp_read
                    name = sesam_request.user!(proof: false)
                    enrolled = sesam_totps { it.of(name) }
                    answer({ enrolled: !enrolled.nil?,
                             created_at: enrolled&.created_at&.xmlschema(3) })
                end

                # A new secret, shown once (`secret`, and `uri` for the
                # app), and `pending`, the token that carries it sealed
                # until a first code proves the app holds it: nothing is
                # kept before.
                def totp_secret
                    sesam_totp_none!(sesam_request.user!)
                    name = sesam_request.confirm!(sesam_request.body)
                    totp = sesam_totp!
                    secret = totp.generate
                    pending = sesam.session.tokens.issue(
                        "totp", name, data: totp.seal(name, secret),
                                      seconds: ENROLLING
                    )
                    answer({ secret:, uri: totp.uri(name, secret), pending: })
                end

                # The secret `pending` carries enrolled, its first code
                # given (`totp`), and that step spent.
                def totp_enrol
                    asking = sesam_request
                    name = asking.user!
                    sealed = sesam_totp_pending!(name)
                    step = sesam_totp_step(name, sealed, asking.body["totp"])
                    asking.refuse(403, :second_refused, "totp") unless step
                    sesam_totp_pending_spent!
                    sesam_totp_enrolled!(name, sealed, step)
                    sesam_notify(name, :totp)
                    status(201)
                    answer({ enrolled: true })
                end

                # Confirmed once an app is found to remove: a change that
                # cannot be made spends no proof.
                def totp_remove
                    sesam_totp_some!(sesam_request.user!)
                    name = sesam_request.confirm!(sesam_request.body)
                    sesam_totp_written(name) do |totps|
                        removed = totps.remove(name)
                        next if removed.positive?
                        sesam_request.refuse(404, :totp_none)
                    end
                    sesam_notify(name, :totp_removed)
                    answer({ enrolled: false })
                end

                private

                # Whether `code` is `name`'s app's, for a step not used
                # yet, which it spends: at a sign-in and a confirmation
                # alike, a code serves once. In `store` where one is held
                # open.
                def sesam_totp_holds?(name, code, store = nil)
                    enrolled = sesam_totps(store) { it.of(name) } or
                        return false
                    step = sesam_totp_step(name, enrolled.secret, code)
                    !step.nil? &&
                        sesam_totps(store) { it.spend!(enrolled, step) }
                end

                # The step `code` was made for, under the secret `sealed`
                # holds for `name`; nil for none, or a secret that does
                # not open.
                def sesam_totp_step(name, sealed, code)
                    totp = sesam_totp!
                    secret = totp.unseal(name, sealed) or return nil
                    totp.step_of(secret, code)
                end

                # The sealed secret the body's pending enrolment carries,
                # for `name`, not spent yet; 404 pending_closed else.
                def sesam_totp_pending!(name)
                    found = sesam.session&.tokens&.redeem("totp", totp_token)
                    if found&.name == name &&
                       !sesam.tokens.spent?(totp_token_key)
                        return found.data
                    end
                    sesam_request.refuse(404, :pending_closed, "pending")
                end

                # The pending enrolment spent, once its code was right: a
                # code mistyped leaves it open.
                def sesam_totp_pending_spent!
                    return if sesam.tokens.spend!(totp_token_key)
                    sesam_request.refuse(404, :pending_closed, "pending")
                end

                def totp_token = sesam_request.body["pending"].to_s

                def totp_token_key = "totp:#{totp_token}"

                # `sealed` kept as `name`'s, its first `step` spent; 409
                # where they enrolled meanwhile.
                def sesam_totp_enrolled!(name, sealed, step)
                    sesam_totp_written(name) do |totps|
                        totps.spend!(totps.enrol(name, sealed), step)
                    end
                rescue Totps::Error
                    sesam_request.refuse(409, :totp_enrolled)
                end

                # 404 totp_none where `name` has no app set up.
                def sesam_totp_some!(name)
                    return if sesam_totps { it.of(name) }
                    sesam_request.refuse(404, :totp_none)
                end

                def sesam_totp_none!(name)
                    return unless sesam_totps { it.of(name) }
                    sesam_request.refuse(409, :totp_enrolled)
                end

                # 404 where TOTP is no proof here.
                def sesam_totp!
                    sesam.totp || sesam_request.refuse(404, :totp_off)
                end

                # The enrolments, in `store` where the caller holds one open
                # (a store that is a lock is taken once), else in one
                # opened for them.
                def sesam_totps(store = nil)
                    sesam_totp!
                    return yield sesam.totps_in(store) if store
                    sesam.store { yield sesam.totps_in(it) }
                end

                # The block's change to `name`'s enrolment, told the
                # application in its transaction (SessionRoutes#
                # sesam_changed_in: 409 where it rolled it back).
                def sesam_totp_written(name)
                    sesam.store do |store|
                        part(SessionRoutes).sesam_changed_in(store, name) do
                            yield sesam.totps_in(store)
                        end
                    end
                end
            end
        end
    end
end
