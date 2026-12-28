# frozen_string_literal: true

module Sesam
    module Web
        # A user's authenticator app (TOTP, Sesam::Totp), where a
        # list names it (Settings#confirms): enrolled by a code of
        # its own before anything is kept, removed, and checked as a
        # second proof or a confirmation (#holds?). Enrolling
        # and removing are changes of a way in: confirmed
        # (sesam_confirm!).
        class TotpRoutes < Part
            ROUTES = [Route.new(:get, "/totp", :totp_read),
                      Route.new(:post, "/totp/secret", :totp_secret),
                      Route.new(:post, "/totp", :totp_enrol),
                      Route.new(:delete, "/totp", :totp_remove)].freeze

            def totp_read
                name = sesam_request.user!(proof: false)
                enrolled = totps { it.of(name) }
                answer({ enrolled: !enrolled.nil?,
                         created_at: enrolled&.created_at&.xmlschema(3) })
            end

            # A new secret, shown once (`secret`, and `uri` for the
            # app), and `pending`, the token that carries it sealed
            # until a first code proves the app holds it: nothing is
            # kept before.
            def totp_secret
                totp_none!(sesam_request.session_user!)
                name = confirm.way_in_caller!(sesam_request.body, :totp_added)
                totp = totp!
                secret = totp.generate
                answer({ secret:, uri: totp.uri(name, secret),
                         pending: totp_pending(name, totp, secret) })
            end

            # The secret `pending` carries enrolled (a token of the
            # purpose "totp", lasting ten minutes), its first code
            # given (`totp`), and that step spent; 404 totp_off before
            # any token is read where TOTP is no proof here.
            def totp_enrol
                asking = sesam_request
                name = asking.session_user!
                totp!
                proved, sealed = totp_pending!(name)
                step = totp_step(name, sealed, asking.body["totp"])
                asking.refuse(403, :second_refused, "totp") unless step
                totp_enrolled!(name, sealed, step, proved)
                status(201)
                answer({ enrolled: true })
            end

            # Confirmed once an app is found to remove: a change that
            # cannot be made spends no proof.
            def totp_remove
                name = sesam_request.session_user!
                totp_some!(name)
                confirm.changed!(sesam_request.body,
                                 :totp_removed) do |user, store|
                    removed = sesam.totps_in(store, guarded: true)
                                   .remove(user)
                    next if removed.positive?
                    sesam_request.refuse(404, :totp_none)
                end
                answer({ enrolled: false })
            end

            # Whether `code` is `name`'s app's, for a step not used
            # yet, which it spends: at a sign-in and a confirmation
            # alike, a code serves once. A secret under a previous key
            # is resealed under the current one. In the request's store.
            def holds?(name, code)
                held = step_held(name, code) or return false
                step_spent!(held)
            end

            # The enrolment of `name`'s whose app made `code`, and its
            # step, checked and not spent (#step_spent! spends it); nil
            # for none.
            def step_held(name, code)
                enrolled = totps { it.of(name) } or return nil
                step = totp_step(name, enrolled.secret, code) or return nil
                [enrolled, step]
            end

            # The step #step_held found spent, the secret resealed where
            # it was under a previous key; false where it was used or
            # the enrolment changed meanwhile. In the request's store.
            def step_spent!(held)
                enrolled, step = held
                resealed = totp!.resealed(enrolled.user, enrolled.secret)
                totps { it.spend!(enrolled, step, resealed:) }
            end

            # The enrolments, in the request's store (Request#store).
            def totps
                totp!
                store { yield sesam.totps_in(it) }
            end

            private

            # The step `code` was made for, under the secret `sealed`
            # holds for `name`; nil for none, or a secret that does
            # not open.
            def totp_step(name, sealed, code)
                totp = totp!
                secret = totp.unseal(name, sealed) or return nil
                totp.step_of(secret, code)
            end

            # The pending enrolment's token, carrying `secret` sealed
            # for `name` after the confirmation (Confirm#confirmed,
            # CarriedProof), bound to the generations it held
            # (Confirm#confirmed_gens).
            def totp_pending(name, totp, secret)
                data = CarriedProof.wrap(confirm.confirmed,
                                         totp.seal(name, secret))
                gens = confirm.confirmed_gens
                store do |store|
                    tokens.issue("totp", name, store:, data:, gens:)
                end
            end

            # The confirmation and the sealed secret the body's pending
            # enrolment carries (CarriedProof), for `name`, not spent
            # yet; 404 pending_closed else, for one carrying no
            # confirmation too.
            def totp_pending!(name)
                found = store do |store|
                    tokens&.read("totp", totp_token, store:, held:)
                end
                carried = CarriedProof.unwrap(found.data) if found&.user == name
                carried or sesam_request.refuse(404, :pending_closed, "pending")
            end

            # The pending enrolment spent in `store`, once its code was
            # right: a code mistyped leaves it open.
            def totp_pending_spent!(store)
                return if tokens.spend!("totp", totp_token, store:, held:)
                sesam_request.refuse(404, :pending_closed, "pending")
            end

            def totp_token = sesam_request.body["pending"].to_s

            # `sealed` kept as `name`'s, its first `step` and the
            # pending enrolment spent with it, in one Change recording
            # the confirmation `proved`; 409 where they enrolled
            # meanwhile.
            def totp_enrolled!(name, sealed, step, proved)
                change(name, :totp_added) do |store, change|
                    change.proved(proved)
                    totp_pending_spent!(store)
                    totps = sesam.totps_in(store, guarded: true)
                    totps.spend!(totps.enrol(name, sealed), step)
                end
            rescue Totps::Error
                sesam_request.refuse(409, :totp_enrolled)
            end

            # 404 totp_none where `name` has no app set up.
            def totp_some!(name)
                return if totps { it.of(name) }
                sesam_request.refuse(404, :totp_none)
            end

            def totp_none!(name)
                return unless totps { it.of(name) }
                sesam_request.refuse(409, :totp_enrolled)
            end

            # 404 where TOTP is no proof here.
            def totp!
                sesam.totp || sesam_request.refuse(404, :totp_off)
            end
        end
    end
end
