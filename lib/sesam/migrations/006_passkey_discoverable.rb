# frozen_string_literal: true

# Whether a passkey is stored by its authenticator (discoverable, signing
# in without a name) or a security key offered by its id. Every one
# registered before was asked to be stored: true.
Sequel.migration do
    up do
        alter_table(:passkeys) do
            add_column :discoverable, TrueClass, null: false, default: true
        end
    end

    down do
        alter_table(:passkeys) { drop_column :discoverable }
    end
end
