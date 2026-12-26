# frozen_string_literal: true

require "openssl"
require "securerandom"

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

            Invite = Data.define(:id, :user, :created_at, :expires_at,
                                 :used_at)

            # A new invitation for `name`, lasting `seconds`; the ones still
            # open withdrawn, so that only the newest link works. The token,
            # shown once: given to the block too, in the transaction, so
            # that what fails there (a mail) leaves nothing issued; nil
            # where the block rolls it back (store.rollback!), a token
            # that would open nothing. One per user, a key of the store:
            # another inserted between the withdrawal and the insert (a
            # Conflict, before the block runs) is met by issuing it
            # again, once; not inside a caller's transaction, which a
            # refused insert may have aborted (PostgreSQL).
            def invite(name, seconds: INVITE_FOR, now: Time.now, &)
                token = SecureRandom.urlsafe_base64(32)
                again = !@store.in_transaction?
                begin
                    kept = issue(name, token, now, seconds, &)
                rescue Conflict
                    raise unless again
                    again = false
                    retry
                end
                token if kept
            end

            # The open invitation `token` is, or nil: unknown, used and
            # lapsed alike.
            def invitation(token, now: Time.now)
                return nil if token.to_s.empty?
                row = @store.all(:invites, digest: digest(token), used_at: nil)
                            .find { open?(it, now) }
                row && Invite.new(**Stamp.times(row.slice(*Invite.members),
                                                :created_at, :expires_at,
                                                :used_at))
            end

            # Spends `token`, once: its row deleted, and the block, given
            # its user, run in the same transaction, so what it sets (a
            # password) is kept only with the invitation spent, and an
            # invitation spent only with it. The user, or nil for a token
            # not open; two accepting at once, one wins: the one that
            # deletes no row spends nothing.
            def accept_invitation(token, now: Time.now)
                @store.transaction do
                    invite = invitation(token, now:)
                    next nil unless invite
                    spent = @store.delete(:invites, id: invite.id,
                                                    digest: digest(token))
                    next nil unless spent == 1
                    yield invite.user if block_given?
                    invite.user
                end
            end

            # Withdraws `name`'s open invitations, a mailed recovery link
            # among them: none of their links works any more. How many
            # were open.
            def uninvite(name, now: Time.now)
                @store.transaction { withdraw(found!(name), now) }
            end

            private

            # `name`'s invitations withdrawn and the one by `token`
            # inserted, the block given the token, in one transaction.
            def issue(name, token, now, seconds)
                @store.transaction do
                    name = found!(name)
                    withdraw(name, now)
                    @store.insert(:invites, issued(name, token, now, seconds))
                    yield token if block_given?
                    true
                end
            end

            def open_invites(name, now)
                @store.all(:invites, user: name, used_at: nil)
                      .select { open?(it, now) }
            end

            def open?(row, now) = row[:expires_at] > Stamp.ms(now)

            # The row of `name`'s invitation by `token`, issued `now`.
            def issued(name, token, now, seconds)
                { user: name, digest: digest(token), created_at: Stamp.ms(now),
                  expires_at: Stamp.ms(now + seconds) }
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
