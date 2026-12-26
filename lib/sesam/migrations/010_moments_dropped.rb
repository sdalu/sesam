# frozen_string_literal: true

# A user's sessions, and what is given on their behalf, end by their
# generations alone (sessions_gen, given_gen): the moments they once
# ended by go. A column gone already is not dropped again: a run
# stopped half way, where no transaction undoes DDL (MySQL), completes
# on the next. Going back adds them as 0, nothing ended.
Sequel.migration do
    up do
        gone = %i[sessions_since given_since] & self[:users].columns!
        alter_table(:users) { gone.each { drop_column it } }
    end

    down do
        alter_table(:users) do
            add_column :sessions_since, :Bignum, null: false, default: 0
            add_column :given_since, :Bignum, null: false, default: 0
        end
    end
end
