# frozen_string_literal: true

# The sessions users hold, where the application has them listed
# (Settings#own_sessions?), empty otherwise: whose, how each was given and
# by whom, the generations it was given under, the browser it was given
# to, and when it was given, last seen and lapses. A table there already
# is left by a run stopped half way (MySQL undoes no DDL), and its indexes
# are then made; one without these columns is the application's: refused.
Sequel.migration do
    up do
        columns = %i[id user how given_by agent sessions_gen given_gen
                     created_at seen_at expires_at]
        if table_exists?(:user_sessions) &&
           self[:user_sessions].columns!.sort != columns.sort
            raise Sesam::Error, "user_sessions is a table of the " \
                                "application's, and sesam's now: rename " \
                                "it, then migrate again"
        end
        create_table?(:user_sessions) do
            String :id, primary_key: true
            foreign_key :user, :users, type: String, null: false,
                                       on_delete: :cascade
            String :how, null: false
            String :given_by
            String :agent
            String :sessions_gen, null: false
            String :given_gen, null: false
            Bignum :created_at, null: false
            Bignum :seen_at, null: false
            Bignum :expires_at, null: false
        end
        %i[user expires_at].each do |column|
            there = indexes(:user_sessions).each_value.map { it[:columns] }
            next if there.include?([column])
            alter_table(:user_sessions) { add_index column }
        end
    end

    down do
        drop_table(:user_sessions)
    end
end
