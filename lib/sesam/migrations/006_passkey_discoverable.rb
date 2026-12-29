# frozen_string_literal: true

# Whether a passkey is stored by its authenticator (discoverable, signing
# in without a name) or a security key offered by its id. Every one
# registered before was asked to be stored: true. A column there already
# is not added again: a run stopped half way, where no transaction
# undoes DDL (MySQL), completes on the next.
Sequel.migration do
    up do
        unless self[:passkeys].columns!.include?(:discoverable)
            alter_table(:passkeys) do
                add_column :discoverable, TrueClass, null: false, default: true
            end
        end
    end

    down do
        alter_table(:passkeys) { drop_column :discoverable }
    end
end
