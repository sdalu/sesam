# frozen_string_literal: true

require "securerandom"

module Sesam
    module Web
        # A link asked for from the sign-in screen, where the settings
        # allow it (Settings#recovery): by a login name or anything the
        # application knows a user by (sesam_named: an email address),
        # answered the same whether or not it names anyone, so that
        # asking tells nobody who exists. For a user the application
        # can reach (sesam_reached?, which mails the link), an invitation
        # lasting recovery_for; for anyone else, nothing, and their open
        # invitation stays theirs. Open to all (OPEN); counted by
        # address (429 past BY_PEER) and, silently, by name (BY_NAME a
        # throttle's window, BY_DAY a day, the day's count the
        # application's own, DAILY), so that nobody is mailed without
        # end, not even by someone waiting out each window.
        #
        # Answered before the link is handed over, which runs on a
        # thread of its own: a mail takes its time only for a user who
        # exists, and an answer that waited for it would tell who does.
        # The hooks it calls (sesam_reached?, sesam_asked) run there,
        # off the request's thread, its thread-locals unset; the thread
        # is the env's HANDOVER, for whoever must wait for it.
        module Recovery
            BY_PEER = 20
            BY_NAME = 3
            BY_DAY = 10
            HANDOVER = "sesam.handover"
            DAILY = :sesam_recovery_daily

            def self.registered(app)
                app.helpers Helpers
                app.set(DAILY, Throttle.new(window: 86_400))
                app.post("/session/recover") { recover }
            end

            # What the route above calls.
            module Helpers
                def recover
                    recovery!
                    asked!
                    name = recovered(sesam_request.body["who"].to_s.strip)
                    handed_over(name) if name
                    status(202)
                    answer({ asked: true })
                end

                private

                # Each ask counted by address: past BY_PEER, 429.
                def asked!
                    peer = "recover:#{limits.sign_in_peer}"
                    wait = sesam.throttle.attempt!(peer, BY_PEER)
                    limits.too_many!(wait) if wait
                end

                # 404 where links are not asked for here.
                def recovery!
                    return if sesam.recovery
                    sesam_request.refuse(404, :recovery_off)
                end

                # The user `who` names: a login, else whom the
                # application knows by it, both asked whichever answers;
                # nil for none, or for one asked for too often.
                def recovered(who)
                    return nil if who.empty? || who.length > 254
                    login = sesam.with_users { it.named(who) }
                    named = sesam_named(who)
                    name = login || named
                    name if name && name_counted?(name)
                end

                # Whether `name` may be mailed once more, by the window
                # and by the day; the ask counted by both where it may.
                def name_counted?(name)
                    key = "recover-name:#{name}"
                    counts = { sesam.throttle => BY_NAME,
                               settings.public_send(DAILY) => BY_DAY }
                    counted_by_all?(key, counts)
                end

                # Whether `key` is counted by every throttle of `counts`
                # (throttle => limit), each one first; where one is at its
                # limit, what the others counted is taken back.
                def counted_by_all?(key, counts)
                    now = Time.now
                    counted = []
                    counts.each do |count, limit|
                        if count.attempt!(key, limit, now:)
                            counted.each { it.release!(key, now) }
                            return false
                        end
                        counted << count
                    end
                    true
                end

                # The link handed over after the answer; a failure said on
                # the server's output, the only one left to tell: by its
                # class and a random id to find it by, never its message,
                # which may hold an address or the link itself.
                def handed_over(name)
                    request.env[HANDOVER] = Thread.new do
                        invited(name)
                    rescue StandardError => e
                        warn "sesam: no link for #{name}: #{e.class} " \
                             "(id #{SecureRandom.hex(8)})"
                    end
                end

                # An invitation for `name`, kept only if the application
                # handed it over, and then told it (sesam_asked) in the
                # same transaction.
                def invited(name)
                    sesam.store do |store|
                        seconds = sesam.recovery_for
                        sesam.users_in(store).invite(name, seconds:) do |token|
                            store.rollback! unless sesam_reached?(name, token)
                            sesam_asked(name, store)
                        end
                    end
                end
            end
        end
    end
end
