# frozen_string_literal: true

require "tmpdir"

require "cli_support"

# A database that does not answer is said in a line, as a refusal: busy
# with the application's write, not migrated.
class CLIDatabaseTest < Minitest::Test
    include CLISupport

    def test_a_database_busy_with_another_write
        two_on_one do |theirs, ours|
            theirs.transaction { assert_equal 1, on(ours, "signout", "bob") }
            assert_equal "app user: SQLite3::BusyException: database is " \
                         "locked\n", err
            assert_equal 0, on(ours, "signout", "bob")
        end
    end

    # The statement is left out: it may hold what is kept.
    def test_a_database_not_migrated
        assert_equal 1, on(Sesam::SequelStore.new(Sequel.sqlite), "list")
        assert_match(/no such table: users/, err)
        assert_equal 1, err.lines.size
        refute_match(/SELECT/, err)
    end

    private

    # Two stores on one file, holding bob.
    def two_on_one
        Dir.mktmpdir("sesam-cli") do |dir|
            stores = Array.new(2) { opened(dir) }
            Sesam.migrate(stores.first.db)
            Sesam::Users.new(stores.first).add("bob")
            yield(*stores)
            stores.each { it.db.disconnect }
        end
    end

    def opened(dir)
        Sesam::SequelStore.new(Sequel.sqlite("#{dir}/u.db", timeout: 100))
    end

    def on(store, *words)
        @store = store
        cli(*words)
    end
end
