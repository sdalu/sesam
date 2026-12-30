# frozen_string_literal: true

# A user is locked since a moment (Users#lock!), or is not: none of
# those there. A column there already is not added again: a run stopped
# half way, where no transaction undoes DDL (MySQL), completes on the
# next. Going back unlocks everyone.
Sequel.migration do
    up do
        unless self[:users].columns!.include?(:locked_at)
            alter_table(:users) { add_column :locked_at, :Bignum }
        end
    end

    down do
        alter_table(:users) { drop_column :locked_at }
    end
end
