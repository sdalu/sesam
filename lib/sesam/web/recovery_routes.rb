# frozen_string_literal: true

require "securerandom"

module Sesam
    module Web
        # A link asked for from the sign-in screen, where the settings
        # allow it (Settings#recovery): by a login name or anything the
        # application knows a user by (sesam_named: an email address),
        # answered the same whether or not it names anyone, so that
        # asking tells nobody who exists. For a user the application
        # can reach (sesam_reachable?), an invitation lasting
        # recovery_for, kept, then handed over (sesam_send_invitation,
        # which mails the link), unless they hold an invitation an
        # administrator gave them; for anyone else, nothing, and their
        # open invitation stays theirs. Open to all; counted by address
        # (429 past BY_PEER) and, silently, by name (BY_NAME the
        # throttle's window, BY_DAY a day: Settings#recovery_daily),
        # so that nobody is mailed without end, not even by someone
        # waiting out each window.
        #
        # The request does the same work whoever is named: the shape
        # checked, the address counted, a Recover event delivered to
        # the outbox (Settings#outbox), 202. The lookups, the bounds by
        # name and the hooks (sesam_named, sesam_reachable?,
        # sesam_recovery_asked, sesam_send_invitation) run there, off
        # the request's thread, its thread-locals unset: a mail takes
        # its time only for a user who exists, and an answer that
        # waited for it would tell who does.
        class RecoveryRoutes < Part
            BY_PEER = 20
            BY_NAME = 3
            BY_DAY = 10

            ROUTES = [Route.open_to_all(:post, "/session/recover",
                                        :recover)].freeze

            def recover
                recovery!
                asked!
                who = sesam_request.body["who"].to_s.strip
                recovering(who) if shaped?(who)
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

            # Whether `who` may name anyone at all.
            def shaped?(who) = !who.empty? && who.length <= 254

            # What `who` names handed a link by the outbox's workers.
            def recovering(who)
                work = -> { recovered(who) }
                sesam.outbox.deliver(Outbox::Event.new(kind: :recover, work:))
            end

            # The user `who` names, reachable and not asked for too
            # often, handed a link: the invitation kept first, then
            # handed over. None while they hold an administrator's
            # invitation, which a link would withdraw.
            def recovered(who)
                name = named(who)
                return unless name && name_counted?(name)
                return unless sesam_reachable?(name)
                return if sesam.with_users { it.invited?(name) }
                token = invited(name) and handed_over(name, token)
            end

            # The user `who` names: a login, else whom the application
            # knows by it, both asked whichever answers; nil for none.
            def named(who)
                login = sesam.with_users { it.named(who) }
                named = sesam_named(who)
                login || named
            end

            # Whether `name` may be mailed once more, by the window
            # and by the day; the ask counted by both where it may.
            def name_counted?(name)
                key = "recover-name:#{name}"
                counts = { sesam.throttle => BY_NAME,
                           sesam.recovery_daily => BY_DAY }
                counted_by_all?(key, counts)
            end

            # Whether `key` is counted by every throttle of `counts`
            # (throttle => limit), each one first; where one is at its
            # limit, what the others counted is taken back.
            def counted_by_all?(key, counts)
                now = Throttle.now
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

            # An invitation for `name`, issued by recovery
            # (Invite#recovery), kept in a short transaction that tells
            # it (sesam_recovery_asked); its token, nil where that rolled
            # it back: nothing to hand over.
            def invited(name)
                sesam.store do |store|
                    seconds = sesam.recovery_for
                    users = sesam.users_in(store)
                    users.invite(name, seconds:, recovery: true) do
                        sesam_recovery_asked(name, store)
                    end
                end
            end

            # `token` handed to `name` once kept; a failure said on the
            # server's output, the only one left to tell: by its class
            # and a random id to find it by, never its message, which
            # may hold an address or the link itself. The invitation
            # stays, unused, to lapse.
            def handed_over(name, token)
                sesam_send_invitation(name, token)
            rescue StandardError => e
                warn "sesam: no link for #{name}: #{e.class} " \
                     "(id #{SecureRandom.hex(8)})"
            end
        end
    end
end
