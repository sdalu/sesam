# frozen_string_literal: true

require "rack"

require "fork_support"
require_relative "../examples/support"

# The store an example opens, under a server that forks its workers
# after the boot (puma's, preloading the application): a database kept
# is let go of before, since a connection open at the fork serves no
# worker.
class ExampleStoreTest < Minitest::Test
    include ForkSupport

    ROOT = File.expand_path("..", __dir__)
    EXAMPLES = Dir.children(File.join(ROOT, "examples"))
                  .select { File.exist?("#{ROOT}/examples/#{it}/config.ru") }

    def test_an_example_s_boot_leaves_no_connection_open
        opened = EXAMPLES.to_h do |name|
            db, size = kept_boot(name)
            assert db.table_exists?(:users), "#{name}: no database was migrated"
            [name, size]
        ensure
            db&.disconnect
        end
        assert_equal EXAMPLES.to_h { [it, 0] }, opened,
                     "connections left open by a boot"
    end

    # One in memory is lost with its connection, however it is named.
    def test_a_database_in_memory_is_not_let_go_of
        held = ENV.fetch("SESAM_DATABASE_URL", nil)
        ["sqlite:/", "sqlite::memory:"].each do |url|
            ENV["SESAM_DATABASE_URL"] = url
            store = SesamExample.sequel
            SesamExample.let_go(store)
            assert store.db.table_exists?(:users), "#{url}: lost"
        end
    ensure
        ENV["SESAM_DATABASE_URL"] = held
    end

    def test_a_store_disconnected_before_a_fork_serves_the_child
        db = Sequel.sqlite("#{@dir}/users.db")
        Sesam.migrate(db)
        users = Sesam::Users.new(Sesam::SequelStore.new(db))
        users.add("ann")
        db.disconnect
        assert_done(forked { users.add("bob") && users.names.size == 2 })
        assert_equal %w[ann bob], users.names
        db.disconnect
    end

    private

    # examples/NAME booted on a database kept (a file in @dir): that
    # database, and the connections the boot left open.
    def kept_boot(name)
        held = ENV.to_h.slice("SESAM_DATABASE_URL", "SESAM_EXAMPLE")
        ENV.update("SESAM_DATABASE_URL" => "sqlite://#{@dir}/#{name}.db",
                   "SESAM_EXAMPLE" => "1")
        before = Sequel::DATABASES.dup
        config = "#{ROOT}/examples/#{name}/config.ru"
        capture_io { Rack::Builder.parse_file(config) }
        db, = Sequel::DATABASES - before
        [db, db.pool.size]
    ensure
        ENV.update("SESAM_DATABASE_URL" => nil, "SESAM_EXAMPLE" => nil, **held)
    end
end
