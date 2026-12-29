# frozen_string_literal: true

require "fileutils"
require "tmpdir"

require "migrate_support"

# Sesam.migrate on a database at the newest version, as an application
# calls it at each start: it reads the version and does nothing else,
# so that neither another's write lock nor a foreign key of the
# application's that SQLite cannot check stops a start. With a step to
# do, that key is an error, nothing changed.
class MigrateNothingToDoTest < Minitest::Test
    include MigrateSupport

    def test_it_waits_for_no_write_lock
        in_a_file do |path|
            writer = Sequel.sqlite(path)
            Sesam.migrate(writer)
            starting = Sequel.sqlite(path, timeout: 0)
            writer.transaction(mode: :immediate) { Sesam.migrate(starting) }
            assert_equal Sesam::Schema.latest, Sesam::Schema.version(starting)
        ensure
            [writer, starting].compact.each(&:disconnect)
        end
    end

    def test_a_malformed_foreign_key_does_not_stop_it
        db = Sequel.sqlite
        Sesam.migrate(db)
        malformed(db)
        held = held(db)
        Sesam.migrate(db)
        assert_equal held, held(db)
    end

    def test_a_malformed_foreign_key_with_a_step_to_do_changes_nothing
        db = at(14)
        malformed(db)
        was = [held(db), foreign_keys(db)]
        error = assert_raises(Sequel::DatabaseError) { Sesam.migrate(db) }
        assert_match(/foreign key mismatch/, error.message)
        assert_equal was, [held(db), foreign_keys(db)]
    end

    private

    # A table of the application's naming a column no key holds.
    def malformed(db)
        db.create_table(:notes) do
            foreign_key :author, :users, type: String, key: :password
        end
    end

    def in_a_file
        dir = Dir.mktmpdir("sesam-migrate")
        yield File.join(dir, "users.db")
    ensure
        FileUtils.remove_entry(dir)
    end
end
