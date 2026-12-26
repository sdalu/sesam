# frozen_string_literal: true

require "sesam/store"

module Sesam
    class JsonStore
        # The keys a document's tables hold (Store::KEYS), checked on the
        # table as a write would leave it, under the store's lock: what
        # a database's unique indexes are to SequelStore.
        module Keys
            # Conflict where `rows`, a table as it would be, hold a key
            # twice; a nil among a key's values holds none, as in SQL.
            def self.check!(table, rows)
                Store::KEYS.fetch(table, []).each do |key|
                    held = rows.map { it.values_at(*key) }
                               .reject { it.include?(nil) }
                    next if held.uniq.size == held.size
                    raise Conflict, "#{table}: #{key.join(", ")} taken"
                end
            end
        end
    end
end
