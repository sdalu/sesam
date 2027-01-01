# frozen_string_literal: true

require "json"

require "json_store_support"
require "sesam/sequel"

# A store of before a passkey said when it was last used: each there was
# not used yet; a database goes back and forth.
class PasskeyUsedUpgradeTest < Minitest::Test
    def test_a_database_s_passkeys_have_no_use_yet
        db = at(17)
        db[:users].insert(name: "alice", created_at: 0, name_key: "alice",
                          sessions_gen: "s", given_gen: "g", ways_gen: "w")
        db[:passkeys].insert(id: "p1", user: "alice", public_key: "pk",
                             created_at: 0)
        Sesam.migrate(db)
        assert_equal [nil], db[:passkeys].select_map(:used_at)
        at(17, db)
        refute_includes db[:passkeys].columns!, :used_at
    end

    def test_a_file_s_passkeys_have_no_use_yet
        Dir.mktmpdir do |dir|
            path = File.join(dir, "sesam.json")
            old = Sesam::JsonStore::Disk.empty.merge(sesam: 12)
            old[:passkeys] = [{ id: "p1", user: "a", public_key: "pk",
                                sign_count: 0, label: nil, created_at: 0,
                                discoverable: true }]
            File.write(path, JSON.generate(old))
            row = Sesam::JsonStore.new(path).first(:passkeys)
            assert_equal [true, nil], [row.key?(:used_at), row[:used_at]]
        end
    end

    # A column of the application's by that name is not taken for it.
    def test_a_column_of_the_application_s_is_refused
        [[String, "x"], [Integer, 5]].each do |type, value|
            db = at(17)
            db[:users].insert(name: "a", created_at: 0, name_key: "a",
                              sessions_gen: "s", given_gen: "g", ways_gen: "w")
            db.alter_table(:passkeys) { add_column :used_at, type }
            db[:passkeys].insert(id: "p1", user: "a", public_key: "pk",
                                 created_at: 0, used_at: value)
            error = assert_raises(Sesam::Error) { Sesam.migrate(db) }
            assert_match(/passkeys.used_at/, error.message)
        end
    end

    private

    def at(version, db = Sequel.sqlite)
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: version, table: Sesam::Schema::TABLE)
        db
    end
end
