# frozen_string_literal: true

require "openssl"
require "securerandom"

require "sesam/users/invite"

module Sesam
    class Users
        # Invitations (Users): a single-use token, only its digest kept,
        # lasting a week unless told, the newest withdrawing those still
        # open. Spent (#accept_invitation), it sets its user's way in (a
        # password, a passkey) and signs no one in; what is set with it
        # is kept only with it spent. An invitation spent or withdrawn is
        # deleted: nothing reads one, and a row kept would be a digest
        # of the user's kept for nothing. A row marked used (used_at, by
        # a sesam that kept them) stays closed.
        module Invitations
            # How long an invitation lasts unless told.
            INVITE_FOR = 7 * 86_400

            # The Conflict of an invitation's own insert, the one
            # #invite meets by issuing again: one the block raises is
            # the caller's.
            class Taken < Conflict; end
            private_constant :Taken

            # A new invitation for `name`, lasting `seconds`, more than 0
            # (ArgumentError: it would open nothing, and withdraw the one
            # that does; nil: a day,
            # Tokens::LONGEST, for a recovery link, INVITE_FOR for an
            # administrator's), issued by
            # recovery where said (Invite#recovery); the ones still
            # open withdrawn, so that only the newest link works. The token,
            # shown once: given to the block too, in the transaction, so
            # that what fails there (a mail) leaves nothing issued; nil
            # where the block rolls it back (store.rollback!), a token
            # that would open nothing. A recovery link is not issued,
            # nil and no block run, while an invitation is open, an
            # administrator's or a recovery link another ask issued
            # meanwhile: checked in the transaction that would withdraw
            # it, and lasting at most Tokens::LONGEST (ArgumentError).
            # One per user, a key of the store:
            # another inserted between the withdrawal and the insert (a
            # Conflict, before the block runs) is met by issuing it
            # again, once; not inside a caller's transaction, which a
            # refused insert may have aborted (PostgreSQL). A Conflict
            # the block raises is raised at once, the block run once.
            def invite(name, seconds: nil, recovery: false,
                       now: Time.now, &)
                row = issuing(now, seconds, recovery)
                again = !@store.in_transaction?
                begin
                    kept = issue(name, row, &)
                rescue Taken
                    raise unless again
                    again = false
                    retry
                end
                row[:token] if kept
            end

            # The open invitation `token` is, or nil: unknown, used,
            # lapsed and created ahead of the clock (Invite.open?) alike,
            # or its user locked: an older sesam at work on the store,
            # which knows no lock, may have made it since.
            def invitation(token, now: Time.now)
                return nil if token.to_s.empty?
                row = @store.all(:invites, digest: digest(token), used_at: nil)
                            .find { Invite.open?(it, now) }
                Invite.of(row) if row && admitted_gens(row[:user])
            end

            # Spends `token`, once: its row deleted, and the block, given
            # its user and the Invite, run in the same transaction, so
            # what it sets (a password) is kept only with the invitation
            # spent, and an invitation spent only with it. The user, or
            # nil for a token not open; two accepting at once, one wins:
            # the one that deletes no row spends nothing. The user's row
            # is locked before their invitation is touched, as wherever
            # both are written (two taking them in opposite orders would
            # wait for each other), and the invitation read again under
            # it.
            def accept_invitation(token, now: Time.now)
                @store.transaction do
                    invite = invitation(token, now:)
                    next nil unless invite && row_held(invite.user)
                    next nil unless (invite = invitation(token, now:))
                    row = { id: invite.id, digest: digest(token) }
                    next nil unless @store.delete(:invites, **row) == 1
                    yield invite.user, invite if block_given?
                    invite.user
                end
            end

            # Withdraws `name`'s open invitations, a mailed recovery link
            # among them: none of their links works any more. How many
            # were open.
            def uninvite(name, now: Time.now)
                @store.transaction { withdraw(held!(name), now) }
            end

            # Withdraws `name`'s open recovery links (Invite#recovery),
            # an administrator's invitation kept: what a change of their
            # way in, or of the address recovery mails to, calls, so that
            # a link mailed before opens nothing after. How many were
            # open.
            def recovery_withdrawn!(name, now: Time.now)
                @store.transaction do
                    name = held!(name)
                    open = open_invites(name, now).count { it[:recovery] }
                    @store.delete(:invites, user: name, recovery: true)
                    open
                end
            end

            # Revokes every recovery link (Invite#recovery), whoever holds
            # it and whichever application issued it, in one transaction,
            # an administrator's invitation kept: what recovery turned
            # off leaves to be called, once every process serves with it
            # off and their outboxes have drained, so that recovery
            # turned on again opens no link mailed before. How many
            # there were.
            def revoke_recovery_links!
                @store.transaction { @store.delete(:invites, recovery: true) }
            end

            # Whether `name` holds an open recovery link
            # (Invite#recovery): one mailed them that still works.
            def recovering?(name, now: Time.now)
                open_invites(found!(name), now).any? { it[:recovery] }
            end

            # Withdraws the invitation `token` is, open or not: what a
            # link never handed over leaves. How many were: 1 or 0.
            def withdraw_invitation(token)
                @store.delete(:invites, digest: digest(token))
            end

            private

            # `seconds` of a recovery link, at most Tokens::LONGEST: a
            # link outliving a day would outlast what turning recovery
            # off leaves open.
            def bounded!(seconds)
                return if seconds <= Tokens::LONGEST
                raise ArgumentError, "a recovery link lasts at most " \
                                     "#{Tokens::LONGEST} seconds, " \
                                     "not #{seconds}"
            end

            # What #issue is given: a token drawn once, kept through a
            # retry, and what the invitation is.
            def issuing(now, seconds, recovery)
                seconds ||= recovery ? Tokens::LONGEST : INVITE_FOR
                Invite.lasting!(seconds)
                bounded!(seconds) if recovery
                { token: SecureRandom.urlsafe_base64(32), now:, seconds:,
                  recovery: }
            end

            # `name`'s invitations withdrawn and the one `row` says
            # (#issued) inserted, the block given its token, in one
            # transaction; false for a recovery link over any open
            # invitation, or for a user locked, for whom an
            # administrator's is an Error (user_locked). The user's row
            # locked first: another issuing for them waits, and the
            # check holds until the withdrawal.
            def issue(name, row)
                @store.transaction do
                    name = held!(name)
                    next false if row[:recovery] && unasked?(name, row[:now])
                    unlocked!(name)
                    withdraw(name, row[:now])
                    inserted(issued(name, **row))
                    yield row[:token] if block_given?
                    true
                end
            end

            # `row` inserted; Taken where another invitation is there.
            def inserted(row)
                @store.insert(:invites, row)
            rescue Conflict => e
                raise Taken, e.message
            end

            # Whether `name` is given no recovery link: one locked, or
            # holding an open invitation.
            def unasked?(name, now) = locked?(name) || held?(name, now)

            # Whether `name` holds an open invitation: an
            # administrator's, which a link would withdraw, or a
            # recovery link, which their mailbox holds.
            def held?(name, now) = open_invites(name, now).any?

            def open_invites(name, now)
                @store.all(:invites, user: name, used_at: nil)
                      .select { Invite.open?(it, now) }
            end

            # The row of `name`'s invitation by `token`, issued `now`,
            # lasting `seconds`, by recovery or not.
            def issued(name, token:, now:, seconds:, recovery:)
                { user: name, digest: digest(token), created_at: Stamp.ms(now),
                  expires_at: Stamp.ms(now + seconds), recovery: }
            end

            # `name`'s invitations deleted, the lapsed ones with them; how
            # many were open.
            def withdraw(name, now)
                open = open_invites(name, now).size
                @store.delete(:invites, user: name)
                open
            end
        end
    end
end
