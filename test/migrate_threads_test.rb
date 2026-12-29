# frozen_string_literal: true

require "fileutils"
require "tmpdir"

require "migrate_support"

# Threads of one process migrating one SQLite file at once wait for each
# other: one waiting in SQLite's busy timeout would hold Ruby's lock,
# stop the one migrating, and be refused once it is out.
class MigrateThreadsTest < Minitest::Test
    include MigrateSupport

    # The busy timeout, in milliseconds: short, being waited out in full
    # by a thread that waits for the write lock itself.
    TIMEOUT = 200
    LATEST = Sesam::Schema.latest

    def setup
        @dir = Dir.mktmpdir("sesam-migrate")
        @path = File.join(@dir, "users.db")
        @opened = []
    end

    def teardown
        @opened.each(&:disconnect)
        FileUtils.remove_entry(@dir)
    end

    # The second comes as the first makes its first table, each with a
    # database object of its own.
    def test_a_thread_waits_for_the_one_migrating
        second = nil
        first = before(database, /\ACREATE/) do
            other = database
            second = Thread.new { migrated(other) }
            sleep 0.05
        end
        assert_equal LATEST, migrated(first)
        assert_equal LATEST, second.value
    end

    # Two sharing a pool of one connection: neither holds it while it
    # waits for its turn, nor waits for it while the other does.
    def test_threads_sharing_one_connection_do_not_block_each_other
        [@path, nil].each do |path|
            db = database(path, max_connections: 1, pool_timeout: 2)
            at(8, db)
            got = Array.new(4) { Thread.new { migrated(db) } }.map(&:value)
            assert_equal [LATEST] * 4, got
        end
    end

    def test_threads_of_several_databases_all_find_it_migrated
        [0, 8, 14].each do |version|
            @path = File.join(@dir, "#{version}.db")
            at(version, database) if version.positive?
            dbs = Array.new(4) { database }
            got = dbs.map { |db| Thread.new { migrated(db) } }.map(&:value)
            assert_equal [LATEST] * 4, got, "from version #{version}"
        end
    end

    private

    def database(path = @path, **)
        Sequel.sqlite(path, timeout: TIMEOUT, **).tap { @opened << it }
    end

    # The version `db` is migrated to, or what refused it.
    def migrated(db)
        Sesam.migrate(db)
    rescue StandardError => e
        e
    end
end
