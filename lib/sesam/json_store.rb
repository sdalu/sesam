# frozen_string_literal: true

require "monitor"

require "sesam/store"
require "sesam/store/waiting"
require "sesam/json_store/disk"
require "sesam/json_store/forks"
require "sesam/json_store/keys"
require "sesam/json_store/lock"
require "sesam/json_store/transactions"

module Sesam
    # sesam's seven tables as one JSON document at a path (a store:
    # lib/sesam/store.rb). Every call runs in a
    # transaction that reads the document fresh from disk, under an
    # exclusive flock on the sidecar PATH.lock (the data file is replaced
    # by rename, so it cannot carry the lock), and writes it back only if
    # something changed.
    class JsonStore
        include Lock
        include Transactions

        IDS = %i[user_keys invites].freeze

        # The document's, links resolved.
        attr_reader :path

        def initialize(path)
            # Resolved once: a write through a symlink renames over its
            # target, not the link, and every spelling of one file locks
            # the same lock file.
            @path = File.realdirpath(path.to_s)
            @monitor = Monitor.new
            @doc = nil
            @undone = false
            Forks.known(self)
        end

        def all(table, order: [], **equal)
            rows = read { match(table, equal).map { copy(it) } }
            rows.sort_by { |row| order.map { sort_key(row[it]) } }
        end

        def first(table, **equal)
            read { copy(match(table, equal).first) }
        end

        def count(table, **equal) = read { match(table, equal).size }

        # #first: a transaction holds the document's lock whole already.
        def locked(table, **) = first(table, **)

        def insert(table, row)
            written do
                stored = copy(row.transform_keys(&:to_sym))
                Keys.check!(table, rows(table) + [stored])
                id = next_id(table) if IDS.include?(table)
                rows(table) << (id ? stored.merge(id:) : stored)
                id
            end
        end

        # Checked under the lock, so of two claiming a key one wins.
        def claim(table, row)
            written do
                insert(table, row)
                true
            rescue Conflict
                false
            end
        end

        def update(table, changes, **equal)
            written do
                changes = copy(changes.transform_keys(&:to_sym))
                hit = same(match(table, equal))
                Keys.check!(table, rows(table).map do |row|
                    hit.key?(row) ? row.merge(changes) : row
                end)
                hit.each_key { it.merge!(changes) }.size
            end
        end

        def delete(table, **equal)
            written { remove(table, match(table, equal)) }
        end

        # A row whose `column` is nil is not below any bound, as in SQL.
        def delete_before(table, column, bound)
            written do
                remove(table, rows(table).select do |row|
                    !row[column].nil? && row[column] < bound
                end)
            end
        end

        private

        def rows(table)
            unless Store::TABLES.include?(table)
                raise Error, "no such table: #{table.inspect}"
            end
            @doc.fetch(table)
        end

        def remove(table, gone)
            gone = same(gone)
            rows(table).reject! { gone.key?(it) }
            gone.size
        end

        # `rows`, each found by being itself, not by what it holds: in
        # one step whatever their number. By identity from the first: rows
        # alike would be one otherwise.
        def same(rows)
            rows.each_with_object({}.compare_by_identity) do |row, found|
                found[row] = true
            end
        end

        def match(table, equal)
            rows(table).select { |row| equal.all? { |k, v| row[k] == v } }
        end

        def next_id(table) = @doc[:ids][table] += 1

        # `row` with each String its own, unfrozen: what is handed out
        # or taken in shares nothing with the document, so a string
        # changed by the caller afterwards changes no row.
        def copy(row)
            row&.transform_values { it.is_a?(String) ? it.dup : it }
        end

        # A nil sorts before any value.
        def sort_key(value) = value.nil? ? [0] : [1, value]
    end
end
