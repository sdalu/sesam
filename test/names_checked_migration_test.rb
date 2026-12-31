# frozen_string_literal: true

require "json"
require "tmpdir"

require "test_helper"

# Migration 15, and the JSON store's format 10: a store holding a user
# whose name is not one Users::NAME takes (a name sesam once let in,
# a KELVIN SIGN folding to k among them) is refused, each such name
# said as `inspect` shows it, nothing changed: those users are renamed
# before migrating again. A store whose names all match migrates as
# nothing.
class NamesCheckedMigrationTest < Minitest::Test
    BAD = ["Kate", "bob "].freeze

    def setup
        @db = Sequel.sqlite
        migrate(14)
    end

    def migrate(target)
        Sequel::Migrator.run(@db, Sesam::Schema::DIRECTORY,
                             target:, table: Sesam::Schema::TABLE)
    end

    def test_a_name_outside_name_is_refused_nothing_changed
        ["alice", *BAD].each { user(it) }
        said(assert_raises(Sesam::Error) { Sesam.migrate(@db) })
        assert_equal 14, Sesam::Schema.version(@db), "the version moved"
        assert_equal ["alice", *BAD].sort, @db[:users].select_map(:name).sort
    end

    def test_names_that_all_match_migrate
        user("alice")
        Sesam.migrate(@db)
        assert_equal Sesam::Schema.latest, Sesam::Schema.version(@db)
        assert_equal ["alice"], @db[:users].select_map(:name)
    end

    def test_a_json_document_of_format_9_is_refused_left_as_it_was
        document(["alice", *BAD]) do |path|
            written = File.read(path)
            said(assert_raises(Sesam::Error) do
                Sesam::JsonStore.new(path).count(:users)
            end)
            assert_equal written, File.read(path), "the document changed"
        end
    end

    def test_a_json_document_whose_names_match_is_upgraded
        document(["alice"]) do |path|
            assert_equal 1, Sesam::JsonStore.new(path).count(:users)
            assert_equal Sesam::JsonStore::Disk::FORMAT,
                         JSON.parse(File.read(path))["sesam"]
        end
    end

    private

    # The refusal names each bad name as `inspect` shows it, and says
    # how to rename, sesam having no rename: the row's name and
    # name_key, and every table naming the user.
    def said(error)
        BAD.each { assert_includes error.message, it.inspect }
        assert_match(/rename/, error.message)
        ["name_key", *Sesam::Users::OWNED.map(&:to_s)].each do |field|
            assert_includes error.message, field, "how to rename unsaid"
        end
        assert_includes error.message,
                        "passkeys, totps, user_sessions are deleted",
                        "rows bound to the old name said to be moved"
    end

    # The path of a document of format 9 holding users named `names`.
    def document(names)
        Dir.mktmpdir do |dir|
            path = File.join(dir, "store.json")
            old = Sesam::JsonStore::Disk.empty.merge(sesam: 9)
            old[:users] = names.map { row(it) }
            File.write(path, JSON.generate(old))
            yield path
        end
    end

    def row(name)
        { name:, name_key: name.downcase, created_at: 5, password: nil,
          sessions_gen: "S" * 16, given_gen: "G" * 16, ways_gen: "W" * 16 }
    end

    def user(name) = @db[:users].insert(row(name))
end
