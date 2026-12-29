# frozen_string_literal: true

# Each user's TOTP enrolment: the shared secret sealed (Sesam::Totp),
# and the last step a code was accepted for, so that one is used once.
# The table there already is not made again: a run stopped half way,
# where no transaction undoes DDL (MySQL), completes on the next.
Sequel.migration do
    up do
        create_table?(:totps) do
            foreign_key :user, :users, type: String, primary_key: true,
                                       on_delete: :cascade
            String :secret, text: true, null: false
            Bignum :last_step, null: false, default: 0
            Bignum :created_at, null: false
        end
    end

    down do
        drop_table(:totps)
    end
end
