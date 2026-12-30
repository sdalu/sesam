# frozen_string_literal: true

# A user is locked since a moment (Users#lock!), or is not: none of
# those there. A column there already is not added again: a run stopped
# half way, where no transaction undoes DDL (MySQL), completes on the
# next. One holding anything, or of another type, is the application's:
# refused, since its values would be read as locks. Going back unlocks
# everyone.
Sequel.migration do
    up do
        there = schema(:users, reload: true).to_h[:locked_at]
        if there.nil?
            alter_table(:users) { add_column :locked_at, :Bignum }
        elsif there[:type] != :integer ||
              !self[:users].exclude(locked_at: nil).empty?
            raise Sesam::Error, "users.locked_at is a column of the " \
                                "application's, and sesam's now: rename " \
                                "it, then migrate again"
        end
    end

    down do
        alter_table(:users) { drop_column :locked_at }
    end
end
