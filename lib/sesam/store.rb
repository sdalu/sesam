# frozen_string_literal: true

require "securerandom"

module Sesam
    # A store holds sesam's eight tables (users, user_keys,
    # user_addresses, invites, passkeys, totps, spent, user_sessions) as
    # rows, Hashes with Symbol keys; a column not set reads as nil. Two
    # answer to it alike:
    # SequelStore (the application's database) and JsonStore (a file).
    #
    # `equal` is column => value, matched by equality, a nil matching a
    # column not set; anything else is filtered by the caller.
    #
    # - all(table, order: [], **equal): the rows, sorted by the columns
    #   of `order`, a nil first
    # - first(table, **equal), count(table, **equal)
    # - locked(table, **equal): the first row, locked until the
    #   transaction ends (SELECT ... FOR NO KEY UPDATE on PostgreSQL,
    #   FOR UPDATE on another database that has it; SQLite and
    #   JsonStore serialize every write already): the read a later
    #   write of the same transaction depends on, never a read that
    #   writes nothing after it (the gate's)
    # - insert(table, row): the id the store gives a row of user_keys or
    #   invites (never given twice), nil for the other tables; Conflict
    #   where a key of the table (Store::KEYS) is taken
    # - claim(table, row): true where the row is inserted, false where a
    #   key of the table is taken, the row holding it left as it is;
    #   atomic, so of two claiming one key one wins, and nothing raised,
    #   so that a transaction around it goes on
    # - update(table, changes, **equal), delete(table, **equal): the
    #   rows changed or removed; an update matching a count is a
    #   compare-and-set
    # - delete_before(table, column, bound): the rows whose `column` is
    #   below `bound` removed; how many
    # - transaction { }: the block's value, its changes kept together or
    #   not at all (kept when the block is left early, by return, break
    #   or throw; none on an exception, nor in a thread being killed,
    #   where a lone write, outside any, is kept); one opened inside
    #   another joins it
    # - rollback!: the outermost transaction keeps nothing and answers
    #   nil, one the application opened on its own Sequel too; an Error
    #   outside one. Where a rescue of the application's catches it, or
    #   on Sequel a savepoint of its, the block around goes on, and
    #   the outermost keeps nothing all the same: each of the store's
    #   transactions ending after it answers nil, whatever its block's
    #   value, while one the application opened on its own Sequel is
    #   Sequel's to answer (that block's value). A mark the application
    #   makes itself (Sequel's rollback_on_exit) is seen by the store's
    #   transaction where it is the outermost, not by one joining it
    # - in_transaction?
    # - after_commit { }: the block run once the outermost transaction
    #   keeps its writes, never where it keeps none (a rollback!, an
    #   exception), nor where a savepoint it was registered in rolls
    #   back alone (a store that has them); at once outside a
    #   transaction. What a change gives beyond the store (a cookie, a
    #   notice) waits there.
    # - after_rollback { }: the block run where the transaction, or the
    #   savepoint, it was registered in keeps nothing (a rollback!, an
    #   exception); never on a commit nor outside a transaction. What
    #   waited for a commit is taken back there.
    #   Both kinds run once the outermost transaction has ended and the
    #   store is let go of (a savepoint's rollback, at once), each though
    #   another raises, the first failure raised after them
    #   (Store::Waiting); in a transaction the application opened on its
    #   own Sequel, as Sequel runs them
    #
    # A table not among the eight is an Error. A store does not cascade:
    # Users and Passkeys check a user there in the transaction that
    # writes, and Users#remove takes what was a user's itself.
    module Store
        # 16 random base64url characters (96 bits): a user's generation,
        # an enrolment's id.
        def self.random_id = SecureRandom.urlsafe_base64(12)

        # The keys each table holds, enforced by each store (JsonStore
        # under its lock, SequelStore by unique indexes): no two rows
        # share the values of one, a row with a nil among them holding
        # none, as SQL's unique indexes do.
        KEYS = {
            users: [%i[name_key]],
            user_keys: [%i[digest]],
            user_addresses: [%i[address]],
            invites: [%i[digest], %i[user]],
            passkeys: [%i[id]],
            totps: [%i[user]],
            spent: [%i[digest]],
            user_sessions: [%i[id]]
        }.transform_values { |keys| keys.map(&:freeze).freeze }.freeze

        # sesam's tables, the only ones a store reads or writes.
        TABLES = KEYS.keys.freeze
    end

    # Raised by JsonStore's rollback! (SequelStore's raises Sequel's
    # own). Not an Error, as nothing failed.
    class Rollback < StandardError; end
end
