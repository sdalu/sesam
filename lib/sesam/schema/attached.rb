# frozen_string_literal: true

module Sesam
    module Schema
        # What an application put on sesam's tables in an SQLite
        # database: its triggers and its indexes, each by the SQL that
        # made it. A table Sequel makes anew, to change a column's type,
        # loses its triggers and its partial indexes with the old one,
        # and has its other indexes made again without their collations.
        module Attached
            # The block, making `table` anew; what was on the table before
            # and is not there as it was after is made again, in its
            # order, and the last id it gave stays given (.numbered).
            def self.kept(db, table, &)
                before = on(db, table)
                value = numbered(db, table, &)
                after = on(db, table)
                (before - after).each do |row|
                    there = after.any? { it[:name] == row[:name] }
                    dropped(db, row) if there
                    db.run(row[:sql])
                end
                value
            end

            # The block, run with the indexes on an expression gone from
            # sesam's tables, made again after it: Sequel reads no table's
            # indexes where one of them names no column.
            def self.aside(db)
                expressed = Store::TABLES.flat_map { on(db, it) }
                                         .select { expression?(db, it) }
                expressed.each { dropped(db, it) }
                yield.tap { expressed.each { |row| db.run(row[:sql]) } }
            end

            # Refuses a trigger, on any table, naming one of `columns`, which
            # a step is about to drop: SQLite lets go a column a trigger
            # writes, and every write firing it is refused from then on.
            def self.unnamed!(db, columns)
                word = /\b(?:#{columns.join("|")})\b/i
                naming = db[:sqlite_master].where(type: "trigger").order(:name)
                                           .select_map(%i[name sql])
                                           .select { word.match?(it[1]) }
                return if naming.empty?
                raise Error, "Sesam.migrate: a trigger naming a column " \
                             "dropped (#{columns.join(", ")}): " \
                             "#{naming.map(&:first).join(", ")}; drop it, " \
                             "migrate, then make it again without"
            end

            # The block, the last id `table` gave (AUTOINCREMENT) then as
            # it was: a table made anew counts from the rows it was
            # copied, and would give the id of one deleted again.
            def self.numbered(db, table)
                given = last_id(db, table)
                yield.tap do
                    now = last_id(db, table)
                    next if given.nil? || now.to_i >= given
                    row = db[:sqlite_sequence].where(name: table.to_s)
                    row.update(seq: given).positive? or
                        db[:sqlite_sequence].insert(name: table.to_s,
                                                    seq: given)
                end
            end

            # nil where no table of the database's counts so, or this one
            # gave none.
            def self.last_id(db, table)
                counted = db[:sqlite_master].where(name: "sqlite_sequence")
                return if counted.empty?
                db[:sqlite_sequence].where(name: table.to_s).get(:seq)
            end

            # The triggers and indexes on `table`, whatever the case it is
            # named in, but those a constraint of its own makes, which
            # have no SQL.
            def self.on(db, table)
                db[:sqlite_master]
                    .where(type: %w[trigger index],
                           ::Sequel.function(:lower, :tbl_name) => table.to_s)
                    .exclude(sql: nil).order(:rowid)
                    .select(:type, :name, :sql).all
            end

            def self.expression?(db, row)
                return false unless row[:type] == "index"
                db.fetch("PRAGMA index_info(?)", row[:name])
                  .any? { it[:name].nil? }
            end

            def self.dropped(db, row)
                db.run("DROP #{row[:type]} #{Schema.quoted(row[:name])}")
            end
            private_class_method :on, :expression?, :dropped, :numbered,
                                 :last_id
        end
        private_constant :Attached
    end
end
