# frozen_string_literal: true

# A passkey's counter as WebAuthn's is, unsigned 32-bit: past 2**31 a
# signed 32-bit column (PostgreSQL's, MySQL's) refuses it, and the
# passkey signs in no more.
# And an index on `user` for each table a user owns rows of (keys,
# invitations, passkeys), every one read and deleted by user, which a
# foreign key indexes on some databases only. One an application made
# itself is left as it is, and kept going back.
Sequel.migration do
    up do
        Sesam::Schema.kept(self, :passkeys) do
            alter_table(:passkeys) { set_column_type :sign_count, :Bignum }
        end
        %i[user_keys invites passkeys].each do |table|
            owned = indexes(table).values.map { it[:columns] }
            next if owned.include?([:user])
            alter_table(table) { add_index :user }
        end
    end

    down do
        %i[user_keys invites passkeys].each do |table|
            next unless indexes(table).key?(:"#{table}_user_index")
            alter_table(table) { drop_index :user }
        end
        alter_table(:passkeys) { set_column_type :sign_count, Integer }
    end
end
