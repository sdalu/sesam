# frozen_string_literal: true

module Sesam
    module Sinatra
        # A second proof after the first, where the application asks for
        # one (Hooks#sesam_second): the first answered 202 with what may
        # follow and a pending token, no session; the second completes
        # it, giving the session its pair ("password+passkey"). The
        # pending state is a token, not a cookie: no ceremony cookie is
        # taken by it, and nothing is stored.
        module Second
            # How long a first proof waits for its second, in seconds.
            PENDING = 600

            def self.registered(app)
                app.helpers Helpers
                app.post("/session/second/challenge") { second_challenge }
                app.post("/session/second") { second_given }
            end

            # What the routes above, and the first proofs, call.
            module Helpers
                # What a first proof of `name`'s (`first`) answers: the
                # browser signed in, or, where the application asks a
                # second proof, which may follow (202, no session yet,
                # and a pending token for the second call).
                def sesam_signed_in_or_second!(name, first)
                    kinds = sesam_second_asked(name, first)
                    if kinds.empty?
                        signed_in!(name, how: first)
                        return answer({ name: })
                    end
                    status(202)
                    answer({ name:, second: kinds,
                             pending: sesam_pending_for(name, first, kinds) })
                end

                # The options to sign the second proof with a passkey of
                # the pending user's own: their ids offered, so a key
                # that stores none answers; possession is the proof, a
                # key verifying no user among them.
                def second_challenge
                    name, _first, kinds = sesam_pending!
                    sesam_second_kind!(kinds, "passkey")
                    ids = passkey_keys { it.of(name).map(&:id) }
                    options = passkey!.authentication(
                        allow: ids, user_verification: "discouraged"
                    )
                    remember(options.challenge, "second", name)
                    answer(options.as_json)
                end

                # The second proof given: the session, its pair said.
                def second_given
                    name, first, kinds = sesam_pending!
                    sesam_second_throttled!(name)
                    kind = sesam_second_proved!(name, kinds)
                    sesam_pending_spent!
                    sesam_second_forgotten!(name)
                    signed_in!(name, how: "#{first}+#{kind}")
                    answer({ name: })
                end

                private

                # What the application asks after `first` for `name`,
                # among what they can give (#sesam_second_usable), in its
                # order; 403 second_unavailable where it asks and none
                # can be given (an invitation is the way back).
                def sesam_second_asked(name, first)
                    usable = sesam_second_usable(name, first)
                    asked = Array(sesam_second(name, first, usable))
                            .map(&:to_s)
                    return [] if asked.empty?
                    kinds = asked & usable
                    return kinds unless kinds.empty?
                    sesam_refuse(403, :second_unavailable)
                end

                # The second proofs `name` can give after `first`: those
                # offered (Settings#proofs), but the first again, and a
                # passkey only where they have one.
                def sesam_second_usable(name, first)
                    (sesam.proofs - [first]).select do |kind|
                        kind != "passkey" ||
                            passkey_keys { it.of(name).any? }
                    end
                end

                # The pending sign-in the body names: its user, first
                # proof and second kinds; 404 pending_closed for one
                # forged, lapsed, spent, or outlived by the user's
                # sessions ended.
                def sesam_pending!
                    token = session_body["pending"].to_s
                    found = sesam.session&.tokens&.redeem("second", token)
                    unless found && sesam_pending_open?(token, found)
                        sesam_refuse(404, :pending_closed, "pending")
                    end
                    first, kinds = found.data.split(":", 2)
                    [found.name, first, kinds.split]
                end

                # Not spent, nor outlived by the user's sessions ended.
                def sesam_pending_open?(token, found)
                    return false if sesam.tokens.spent?(pending_key(token))
                    sesam.with_users do |users|
                        users.session_valid?(found.name, found.issued)
                    end
                end

                def sesam_pending_for(name, first, kinds)
                    sesam.session.tokens.issue(
                        "second", name, data: "#{first}:#{kinds.join(" ")}",
                                        seconds: PENDING
                    )
                end

                def sesam_pending_spent!
                    key = pending_key(session_body["pending"].to_s)
                    return if sesam.tokens.spend!(key)
                    sesam_refuse(404, :pending_closed, "pending")
                end

                def pending_key(token) = "second:#{token}"

                # The kind the body gives among `kinds`, checked: a
                # passkey's assertion (credential). None given is said,
                # not counted; a wrong one is counted.
                def sesam_second_proved!(name, kinds)
                    if session_body["credential"]
                        sesam_second_kind!(kinds, "passkey")
                        return "passkey" if sesam_second_passkey?(name)
                    else
                        sesam_refuse(403, :confirmation_required, "pending",
                                     by: kinds.join(" "))
                    end
                    sesam_second_failed!(name)
                end

                def sesam_second_kind!(kinds, kind)
                    return if kinds.include?(kind)
                    sesam_refuse(403, :confirmation_required, "pending",
                                 by: kinds.join(" "))
                end

                # Whether the assertion is a passkey of `name`'s, over
                # the challenge their second ceremony was given.
                def sesam_second_passkey?(name)
                    challenge = recalled!("second", name)
                    passkey_keys do |keys|
                        passkey!.authenticate!(ceremony, challenge, keys)
                    end == name
                end
            end
        end
    end
end
