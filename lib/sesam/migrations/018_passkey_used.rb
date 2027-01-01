# frozen_string_literal: true

# A passkey says when it was last used (Passkeys#seen!): none of those
# there, until it is again. A column there already is not added again: a
# run stopped half way, where no transaction undoes DDL (MySQL),
# completes on the next. One holding anything, or of another type, is
# the application's: refused, since its values would be read as uses.
Sequel.migration do
    up do
        there = schema(:passkeys, reload: true).to_h[:used_at]
        if there.nil?
            alter_table(:passkeys) { add_column :used_at, :Bignum }
        elsif there[:type] != :integer ||
              !self[:passkeys].exclude(used_at: nil).empty?
            raise Sesam::Error, "passkeys.used_at is a column of the " \
                                "application's, and sesam's now: rename " \
                                "it, then migrate again"
        end
    end

    down do
        alter_table(:passkeys) { drop_column :used_at }
    end
end
