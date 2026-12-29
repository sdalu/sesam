# frozen_string_literal: true

# Every moment sesam keeps, as milliseconds since the epoch in an
# integer (Sesam::Stamp): a time column reads through the Sequel
# timezone of whichever process reads it. Each row's moment is read
# here as this process reads it, so the conversion is right only when
# it runs with the Sequel timezone the rows were written with, as an
# application migrating its own database does; run otherwise, every
# moment shifts by the offset between the two, and nothing here can
# tell. Each column replaced in place: added, filled, the old dropped
# (SQLite 3.35 or later) and the new renamed together, NOT NULL set
# back. Each column is converted only while it still holds a time (its
# type in the schema), so a run stopped part way, on a database whose
# DDL no transaction undoes (MySQL), completes on the next and converts
# nothing twice: a table done is left as it is, a new column there
# already is not added again, and one whose old column was dropped
# before its rename is renamed. An application's index on one is made
# again on the new.
Sequel.migration do
    up do
        # Each table's key, its moments, and those that may be missing.
        tables = {
            users: [:name, %i[sessions_since created_at], [:sessions_since]],
            user_keys: [:id, %i[created_at], []],
            user_addresses: [:address, %i[created_at], []],
            invites: [:id, %i[created_at expires_at used_at], [:used_at]],
            passkeys: [:id, %i[created_at], []]
        }
        tables.each do |table, (key, columns, optional)|
            Sesam::Schema.kept(self, table) do
                types = schema(table, reload: true)
                        .to_h { |name, info| [name, info[:type]] }
                # Still a time; dropped, its new column waiting for the name.
                timed = columns.select { types[it] && types[it] != :integer }
                waiting = columns.select { types[it].nil? }
                fresh = timed.to_h { [it, :"#{it}_ms"] }
                missing = fresh.values - types.keys
                alter_table(table) do
                    missing.each { add_column it, :Bignum }
                end
                unless timed.empty?
                    self[table].select(key, *timed).each do |row|
                        self[table].where(key => row[key]).update(
                            fresh.to_h { |old, new| [new, row[old] && Sesam::Stamp.ms(row[old])] }
                        )
                    end
                end
                (timed + waiting).each do |old|
                    alter_table(table) do
                        drop_column old if timed.include?(old)
                        rename_column :"#{old}_ms", old
                    end
                end
                alter_table(table) do
                    (columns - optional).each { set_column_not_null it }
                end
            end
        end
    end

    down do
        raise Sequel::Error, "sesam's times are not migrated back"
    end
end
