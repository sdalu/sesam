# frozen_string_literal: true

# Each invitation says whether recovery issued it (`recovery`): a
# reset of "drop_unless_recovery" (Settings) drops a way in for an
# administrator's invitation and keeps it for a recovery link's. Those
# kept before are an administrator's, as none said otherwise. A column
# there already is not added again: a run stopped half way, where no
# transaction undoes DDL (MySQL), completes on the next.
Sequel.migration do
    up do
        unless self[:invites].columns!.include?(:recovery)
            alter_table(:invites) do
                add_column :recovery, TrueClass, null: false, default: false
            end
        end
    end

    down do
        alter_table(:invites) { drop_column :recovery }
    end
end
