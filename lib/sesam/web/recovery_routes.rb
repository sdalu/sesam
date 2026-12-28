# frozen_string_literal: true

module Sesam
    module Web
        # A link asked for from the sign-in screen, where the settings
        # allow it (Settings#recovery): by a login name or anything the
        # application knows a user by (sesam_named: an email address),
        # answered the same whether or not it names anyone, so that
        # asking tells nobody who exists. For a user the application
        # can reach (sesam_reachable?), an invitation lasting
        # recovery[:lasts], kept, then handed over (sesam_send_invitation,
        # which mails the link), unless they hold an invitation an
        # administrator gave them, or a recovery link still open, which
        # their mailbox holds already; for anyone else, nothing, and
        # their open invitation stays theirs. Open to all; counted by
        # address (429 past recover_by_peer) and, silently, by name
        # where a link is mailed (recover_by_name the throttle's
        # window, recover_by_day a day: Settings#recovery_daily,
        # Settings#limits), so that nobody is mailed without end, not
        # even by someone waiting out each window, and asks over an
        # open link, or a link withdrawn, spend none of the day's links.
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

            # Each ask counted by address: past recover_by_peer, 429.
            def asked!
                peer = limits.recover_peer_key
                wait = sesam.throttle.attempt!(peer,
                                               sesam.limits.recover_by_peer)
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
                later = sesam_request.detached.part(RecoveryRoutes)
                work = Detached.later(later, :recovered, who)
                sesam.outbox.deliver(Outbox::Event.new(kind: :recover, work:))
            end

            # The user `who` names, reachable and not asked for too
            # often, handed a link: the invitation kept first, then
            # handed over. None while they hold an administrator's
            # invitation, which a link would withdraw (Users#invite),
            # nor while a recovery link mailed them is open, the ask
            # not counted then.
            def recovered(who)
                name = named(who)
                return unless name && !recovering?(name)
                name_counted(name) { mailed?(name) }
            end

            # Whether a link was made for `name`, the application
            # reaching them, and handed over. The invitation withdrawn
            # on any way out but a link handed over, issuance and
            # hand-over alike: a transaction failing after its commit
            # (an after_commit of sesam_recovery_asked's raising), a
            # hand-over failed, not returning true or cut (outbox_timeout,
            # whose exception is no StandardError, landing in either). An
            # open link nobody may hold would hold back the next ask
            # (#recovered), and a link mailed before a cut then stops
            # working, its user asking again.
            def mailed?(name)
                return false unless sesam_reachable?(name)
                token = nil
                kept = invited(name) { token = it }
                handed = kept && handed_over(name, token)
            ensure
                with_users { it.withdraw_invitation(token) } if
                    token && !handed
            end

            # The user `who` names: a login, else whom the application
            # knows by it, both asked whichever answers; nil for none.
            def named(who)
                login = with_users { it.named(who) }
                named = sesam_named(who)
                login || named
            end

            def recovering?(name) = with_users { it.recovering?(name) }

            # Whether the block mailed `name` a link (true), where they
            # may be mailed once more, by the window and by the day; nil
            # where they may not. The ask is counted by both before the
            # block, so that asks at once are let through the limits at
            # most, and given back where no link went out (no one to
            # reach, an invitation the application rolled back, a
            # hand-over failed, cut or not returning true): the counts
            # by name move only where a link is mailed.
            def name_counted(name)
                key = limits.recover_name_key(name)
                now = Throttle.now
                counted = counted_by_all(key, name_counts, now) or return nil
                made = yield
            ensure
                counted&.each { it.release!(key, now) } unless made
            end

            # The counts by name (throttle => limit).
            def name_counts
                { sesam.throttle => sesam.limits.recover_by_name,
                  sesam.recovery_daily => sesam.limits.recover_by_day }
            end

            # The throttles of `counts` (throttle => limit) that counted
            # `key` at `now`, each in turn, all of them; nil where one is
            # at its limit, what the others counted taken back, as where
            # one raises: an ask counted by some alone would hold the
            # name back for nothing mailed.
            def counted_by_all(key, counts, now)
                counted = []
                counts.each do |count, limit|
                    return nil if count.attempt!(key, limit, now:)
                    counted << count
                end
                all = counted
            ensure
                counted.each { it.release!(key, now) } unless all
            end

            # An invitation for `name`, issued by recovery
            # (Invite#recovery), kept in a short transaction that tells
            # it (sesam_recovery_asked); its token, nil where that rolled
            # it back: nothing to hand over. The token is given to the
            # block first, inside the transaction, so that one failing
            # after its commit leaves it known to withdraw (#mailed?).
            def invited(name)
                store do |store|
                    seconds = sesam.recovery[:lasts]
                    users = sesam.users_in(store)
                    users.invite(name, seconds:, recovery: true) do |token|
                        yield token
                        sesam_recovery_asked(name, store)
                    end
                end
            end

            # Whether `token`, kept, was handed to `name` (true); a
            # failure said on the server's output, the only one left to
            # tell: by its class and a random id to find it by, never its
            # message, which may hold an address or the link itself. Any
            # other result (the default's nil, a return forgotten) is
            # said by its class, never its value, which may be the mail
            # itself; the invitation is then withdrawn (#mailed?).
            def handed_over(name, token)
                result = sesam_send_invitation(name, token)
                return true if true.equal?(result)
                warn "sesam: no link for #{name}: sesam_send_invitation " \
                     "returned #{result.class}"
            rescue StandardError => e
                warn "sesam: no link for #{name}: #{Sesam.failure(e)}"
            end
        end
    end
end
