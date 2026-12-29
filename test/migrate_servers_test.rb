# frozen_string_literal: true

require "fileutils"
require "tmpdir"

require "migrate_support"

# Sesam.migrate on a database made with `servers:`, a primary and its
# read replica or shards, which Sequel tells apart by nothing: called at
# each start, it passes where there is nothing to do, and is refused
# with a step to do, the version being the primary's.
class MigrateServersTest < Minitest::Test
    include MigrateSupport

    def setup
        @dir = Dir.mktmpdir("sesam-migrate")
        @opened = []
    end

    def teardown
        @opened.each(&:disconnect)
        FileUtils.remove_entry(@dir)
    end

    def test_at_the_newest_a_database_with_a_replica_passes
        file("primary", Sesam::Schema.latest)
        db = connect("primary", servers: { read_only: {} })
        assert_equal Sesam::Schema.latest, Sesam.migrate(db)
    end

    def test_with_a_step_to_do_one_is_refused_nothing_changed
        was = held(file("primary", 14))
        db = connect("primary", servers: { read_only: {} })
        error = assert_raises(Sesam::Error) { Sesam.migrate(db) }
        assert_match(/sharded.*without servers:/, error.message)
        assert_equal was, held(connect("primary"))
    end

    # A newer sesam's: there is no step to do, whatever its servers.
    def test_a_database_past_this_sesam_is_too_new
        db = file("primary", Sesam::Schema.latest)
        db[Sesam::Schema::TABLE].update(version: Sesam::Schema.latest + 1)
        [{}, { read_only: {} }].each do |servers|
            assert_raises(Sesam::TooNew) do
                Sesam.migrate(connect("primary", servers:))
            end
        end
    end

    def test_shards_with_a_step_to_do_are_refused
        db = Sequel.sqlite(servers: { other: {} })
        error = assert_raises(Sesam::Error) { Sesam.migrate(db) }
        assert_match(/sharded/, error.message)
        assert_empty db.tables
    end

    def test_a_replica_behind_does_not_stop_a_start
        assert_equal Sesam::Schema.latest,
                     Sesam.migrate(replicated(Sesam::Schema.latest, 14))
    end

    def test_a_replica_not_migrated_at_all_does_not_either
        assert_equal Sesam::Schema.latest,
                     Sesam.migrate(replicated(Sesam::Schema.latest, 0))
    end

    def test_a_replica_ahead_does_not_pass_for_the_primary
        db = replicated(14, Sesam::Schema.latest)
        assert_equal 14, Sesam::Schema.version(db)
        assert_raises(Sesam::Error) { Sesam.migrate(db) }
    end

    # The transaction is what is said first: nothing else is asked of
    # the database inside it.
    def test_inside_a_transaction_that_is_the_refusal
        db = Sequel.sqlite(servers: { read_only: {} })
        error = assert_raises(Sesam::Error) do
            db.transaction { Sesam.migrate(db) }
        end
        assert_match(/inside a caller's transaction/, error.message)
    end

    private

    # A database whose primary is at version `primary`, its replica,
    # another file, at `replica`.
    def replicated(primary, replica)
        file("primary", primary)
        file("replica", replica)
        connect("primary",
                servers: { read_only: { database: path("replica") } })
    end

    def file(name, version)
        db = connect(name)
        version.zero? ? db.run("PRAGMA user_version = 1") : at(version, db)
        db
    end

    def connect(name, **)
        Sequel.sqlite(path(name), **).tap { @opened << it }
    end

    def path(name) = File.join(@dir, "#{name}.db")
end
