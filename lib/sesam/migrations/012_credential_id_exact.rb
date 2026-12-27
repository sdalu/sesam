# frozen_string_literal: true

# A passkey's credential id kept byte for byte, whatever its length: a
# WebAuthn id is up to 1023 bytes, 1364 characters of base64url, and
# two ids may differ by case alone. On MySQL a String is varchar(255)
# under a collation that ignores case, so the id becomes varbinary,
# compared byte for byte and long enough; on PostgreSQL varchar(255)
# becomes text. SQLite keeps any length in any column and compares
# bytes, so its table is left as it is rather than copied anew.
Sequel.migration do
    up do
        case database_type
        when :mysql
            alter_table(:passkeys) do
                set_column_type :id, "varbinary(1364)", null: false
            end
        when :postgres
            alter_table(:passkeys) { set_column_type :id, String, text: true }
        end
    end

    down do
        next if database_type == :sqlite
        alter_table(:passkeys) { set_column_type :id, String, null: false }
    end
end
