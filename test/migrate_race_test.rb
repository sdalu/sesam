# frozen_string_literal: true

require "fileutils"
require "tmpdir"

require "migrate_support"

# Several migrating one new SQLite file at once, as an application's
# processes do at their start: one does it, the others wait for it, or
# are refused once their busy timeout is out, nothing done twice.
class MigrateRaceTest < Minitest::Test
    include MigrateSupport

    ROUNDS = 10

    def setup
        @dir = Dir.mktmpdir("sesam-migrate")
        @path = File.join(@dir, "users.db")
    end

    def teardown = FileUtils.remove_entry(@dir)

    # The second, which does not wait, as the first makes its first
    # table.
    def test_a_second_one_meanwhile_is_refused_the_first_completes
        second = Sequel.sqlite(@path, timeout: 0)
        refused = nil
        first = before(Sequel.sqlite(@path), /\ACREATE/) do
            refused = raised { Sesam.migrate(second) }
        end
        Sesam.migrate(first)
        assert_kind_of Sequel::DatabaseError, refused
        assert_equal [Sesam::Schema.latest], versions(first)
    ensure
        [first, second].compact.each(&:disconnect)
    end

    def test_two_processes_at_once_leave_it_migrated
        ROUNDS.times do |round|
            @path = File.join(@dir, "#{round}.db")
            codes = racing
            assert_includes [[0, 0], [0, 1]], codes
            db = Sequel.sqlite(@path)
            Sesam.migrate(db)
            assert_equal [Sesam::Schema.latest], versions(db)
            db.disconnect
        end
    end

    private

    def versions(db) = db[Sesam::Schema::TABLE].select_map(:version)

    def raised
        yield
        nil
    rescue StandardError => e
        e
    end

    # Each process's exit, sorted: 0 migrated, 1 refused as locked, 2
    # anything else.
    def racing
        go = "#{@path}.go"
        pids = Array.new(2) { fork { exit!(migrate_when(go)) } }
        File.write(go, "")
        pids.map { Process.wait2(it).last.exitstatus }.sort
    end

    def migrate_when(go)
        sleep 0.001 until File.exist?(go)
        Sesam.migrate(Sequel.sqlite(@path))
        0
    rescue Sequel::DatabaseError => e
        e.message.include?("is locked") ? 1 : 2
    rescue StandardError
        2
    end
end
