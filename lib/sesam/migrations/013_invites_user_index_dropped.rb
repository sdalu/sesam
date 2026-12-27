# frozen_string_literal: true

# The plain index on invites.user (migration 8) dropped: the unique
# invites_user_key (migration 9) finds a user's invitation already, and
# a second index on the same column is one more to write at each
# invitation. Only sesam's own, by its name; going back makes it again.
Sequel.migration do
    up do
        if indexes(:invites).key?(:invites_user_index)
            alter_table(:invites) do
                drop_index :user, name: :invites_user_index
            end
        end
    end

    down do
        unless indexes(:invites).key?(:invites_user_index)
            alter_table(:invites) do
                add_index :user, name: :invites_user_index
            end
        end
    end
end
