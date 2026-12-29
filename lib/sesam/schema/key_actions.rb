# frozen_string_literal: true

module Sesam
    module Schema
        # The ON DELETE of every foreign key of an SQLite database,
        # applied to what a block deletes while its foreign keys are
        # off: as SQLite does it, by a trigger a key, so that rows are
        # matched and their own triggers fire alike. CASCADE, SET NULL
        # and SET DEFAULT; a row RESTRICT or NO ACTION would keep is left
        # naming none, for the check to refuse (Sqlite.unbroken).
        class KeyActions
            # A key of `child`: its columns `from`, naming the columns
            # `to` of `parent`, and what a deletion there does.
            Key = Data.define(:child, :from, :parent, :to, :action)

            ACTIONS = ["CASCADE", "SET NULL", "SET DEFAULT"].freeze
            private_constant :Key, :ACTIONS

            # The block, deleting from `table`, run under them.
            def self.under(db, table, &) = new(db).under(table, &)

            def initialize(db)
                @db = db
                # By name in lower case: SQLite minds no case in one.
                @tables = @db[:sqlite_master]
                          .where(type: "table")
                          .exclude(::Sequel.like(:sql, "CREATE VIRTUAL%"))
                          .select_map(:name)
                          .to_h { [it.downcase(:ascii), it] }
                @keys = @tables.values.flat_map { keys_of(it) }
            end

            # The triggers dropped once the block is done; where it
            # raises, they go with the transaction.
            def under(table, &)
                names = @keys.each_with_index.map do |key, index|
                    "sesam_key_#{index}".tap { @db.run(trigger(it, key)) }
                end
                value = cyclic?(table) ? recursively(&) : yield
                names.each { @db.run("DROP TRIGGER temp.#{it}") }
                value
            end

            private

            # The keys of `child` a deletion acts through, those naming a
            # table that is there.
            def keys_of(child)
                pragma("foreign_key_list", child)
                    .select { ACTIONS.include?(it[:on_delete]) }
                    .group_by { it[:id] }.values
                    .filter_map { key(child, it.sort_by { |row| row[:seq] }) }
            end

            # The key of `child` that `rows` describe, a column each.
            def key(child, rows)
                parent = @tables[rows.first[:table].downcase(:ascii)] or
                    return nil
                Key.new(child:, parent:, action: rows.first[:on_delete],
                        to: named(parent, rows),
                        from: rows.map { it[:from] })
            end

            # The columns of `parent` a key's `rows` name: its primary
            # key where they name none.
            def named(parent, rows)
                return rows.map { it[:to] } if rows.first[:to]
                pragma("table_info", parent).select { it[:pk].positive? }
                                            .sort_by { it[:pk] }
                                            .map { it[:name] }
            end

            def trigger(name, key)
                "CREATE TEMP TRIGGER #{name} AFTER DELETE " \
                    "ON main.#{quoted(key.parent)} " \
                    "BEGIN #{acting(key)} WHERE #{naming(key)}; END"
            end

            def acting(key)
                child = quoted(key.child)
                return "DELETE FROM #{child}" if key.action == "CASCADE"
                defaults = key.action == "SET DEFAULT" ? defaults(key) : {}
                "UPDATE #{child} SET " + key.from.map do |column|
                    "#{quoted(column)} = (#{defaults[column] || "NULL"})"
                end.join(", ")
            end

            # Each column's default, as SQL, by its name.
            def defaults(key)
                pragma("table_info", key.child)
                    .to_h { [it[:name], it[:dflt_value]] }
            end

            # The deleted row's column first: its type and its collation
            # are those a key is compared under.
            def naming(key)
                key.to.zip(key.from).map do |to, from|
                    "OLD.#{quoted(to)} = #{quoted(from)}"
                end.join(" AND ")
            end

            # Whether deleting from `table` cascades back to a table it
            # went through: a trigger then fires inside itself.
            def cyclic?(table)
                [table.to_s, *cascaded(table.to_s)].any? do |name|
                    cascaded(name).include?(name)
                end
            end

            # The tables a deletion from `table` deletes from in turn.
            def cascaded(table)
                found = []
                waiting = [table]
                while (parent = waiting.shift)
                    fresh = @keys.select do |key|
                        key.parent == parent && key.action == "CASCADE"
                    end.map(&:child) - found
                    found |= fresh
                    waiting.concat(fresh)
                end
                found
            end

            # The block with triggers firing inside themselves, as key
            # actions do, set back after: asked only for a cycle, and
            # refused beside a trigger of the application's (#alone!).
            def recursively
                alone!
                was = @db.fetch("PRAGMA recursive_triggers").single_value!
                @db.run("PRAGMA recursive_triggers = 1")
                yield
            ensure
                @db.run("PRAGMA recursive_triggers = #{was}") if was
            end

            # Refuses any trigger of the application's: fired inside
            # itself, which it is not where SQLite's own keys act, it
            # could go on to rows it would have left.
            def alone!
                theirs = @db[:sqlite_master].where(type: "trigger")
                                            .order(:name).select_map(:name)
                return if theirs.empty?
                raise Error, "Sesam.migrate: tables cascading in a cycle " \
                             "from sesam's, beside a trigger " \
                             "(#{theirs.join(", ")}): drop it, migrate, " \
                             "then make it again"
            end

            def pragma(name, table)
                @db.fetch("PRAGMA #{name}(#{quoted(table)})").all
            end

            def quoted(name) = Schema.quoted(name)
        end
        private_constant :KeyActions
    end
end
