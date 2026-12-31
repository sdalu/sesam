# frozen_string_literal: true

require "test_helper"

# A key's id is never given twice (Sesam::Store), a migration making its
# table anew included: an SQLite before 3.53, which Sequel has no other
# way to change a column on, counts again from the rows copied.
class IdsKeptMigrationTest < Minitest::Test
    def test_the_id_of_a_key_removed_is_not_given_again
        [3, 1].each do |last|
            db = keyed(last)
            Sesam.migrate(db)
            users = Sesam::Users.new(Sesam::SequelStore.new(db))
            assert_equal last + 1, users.key_for(users.key("alice")).id
        end
    end

    private

    # A database of version 2 on such an SQLite, alice's keys 1 to
    # `last`, the last one removed.
    def keyed(last)
        db = Sequel.sqlite
        db.define_singleton_method(:sqlite_version) { 35_200 }
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: 2, table: Sesam::Schema::TABLE)
        db[:users].insert(name: "alice", created_at: Time.now)
        rows = Array.new(last) { ["alice", "d#{it}", Time.now] }
        db[:user_keys].import(%i[user digest created_at], rows)
        db[:user_keys].where(id: last).delete
        db
    end
end
