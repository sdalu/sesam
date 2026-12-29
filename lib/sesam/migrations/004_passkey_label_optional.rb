# frozen_string_literal: true

# A passkey's label may be missing: one its owner gave none holds none,
# for the page to name in its own language, rather than an English
# word. The ones kept as "unnamed", the word sesam gave them, hold none
# too. On SQLite before 3.53, Sequel copies the table anew to drop the
# NOT NULL.
Sequel.migration do
    up do
        Sesam::Schema.kept(self, :passkeys) do
            alter_table(:passkeys) { set_column_allow_null :label }
        end
        self[:passkeys].where(label: "unnamed").update(label: nil)
    end

    down do
        self[:passkeys].where(label: nil).update(label: "unnamed")
        alter_table(:passkeys) { set_column_not_null :label }
    end
end
