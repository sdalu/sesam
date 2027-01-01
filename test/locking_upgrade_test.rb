# frozen_string_literal: true

require "json"

require "json_store_support"
require "sesam/sequel"

# A store of before the lock: each user there is locked by none, and
# signs in as before; a database goes back and forth.
class LockingUpgradeTest < Minitest::Test
    include JsonStoreSupport

    def test_a_document_of_the_format_before
        made(@store)
        older!
        users = Sesam::Users.new(Sesam::JsonStore.new(@path))
        assert_equal [false, nil], [users.locked?("alice"),
                                    users.list.first.locked]
        assert users.lock!("alice")
        assert_equal Sesam::JsonStore::Disk::FORMAT,
                     JSON.parse(File.read(@path))["sesam"]
    end

    def test_a_database_of_the_version_before
        db = Sequel.sqlite
        Sesam.migrate(db)
        users = made(Sesam::SequelStore.new(db))
        users.lock!("alice")
        steps(db, 15)
        refute_includes db[:users].columns!, :locked_at
        2.times { steps(db, 16) }
        refute users.locked?("alice"), "a column made anew holds no lock"
        assert users.password_match?("alice", "a long enough password")
    end

    # A link an older sesam, still at work on the database, made for one
    # locked: it knows no lock.
    def test_a_link_an_older_process_made_opens_nothing
        users = made(store = TestStore.fresh)
        token = users.invite("alice")
        row = store.first(:invites).except(:id)
        users.lock!("alice")
        store.insert(:invites, row)
        assert_equal [nil, nil], [users.invitation(token),
                                  users.accept_invitation(token)]
        users.unlock!("alice")
        assert_nil users.invitation(token), "it opened once unlocked"
    end

    # A column of the application's by that name is not taken for the
    # lock.
    def test_a_column_of_the_application_s_is_refused
        [[Time, Time.now], [Integer, 5]].each do |type, value|
            db = Sequel.sqlite
            Sesam.migrate(db)
            made(Sesam::SequelStore.new(db))
            steps(db, 15)
            db.alter_table(:users) { add_column :locked_at, type }
            db[:users].update(locked_at: value)
            error = assert_raises(Sesam::Error) { Sesam.migrate(db) }
            assert_match(/users.locked_at/, error.message)
        end
    end

    private

    def made(store)
        Sesam::Users.new(store).tap do |users|
            users.add("alice")
            users.password!("alice", "a long enough password")
        end
    end

    def steps(db, target)
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target:, table: Sesam::Schema::TABLE)
    end

    # The document as format 10 wrote it.
    def older!
        document = JSON.parse(File.read(@path))
        document["users"].each { it.delete("locked_at") }
        File.write(@path, JSON.generate({ **document, "sesam" => 10 }))
    end
end
