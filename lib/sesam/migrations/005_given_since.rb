# frozen_string_literal: true

# A second moment per user, beside sessions_since: what was given on
# their behalf before it (a session someone acting as them holds, a
# one-shot link, an application's token) no longer counts, while their
# own sessions stay. 0 for every user: nothing was ended so yet. A
# column there already is not added again: a run stopped half way, where
# no transaction undoes DDL (MySQL), completes on the next.
Sequel.migration do
    up do
        unless self[:users].columns!.include?(:given_since)
            alter_table(:users) do
                add_column :given_since, :Bignum, null: false, default: 0
            end
        end
    end

    down do
        alter_table(:users) { drop_column :given_since }
    end
end
