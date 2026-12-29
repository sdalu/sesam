# frozen_string_literal: true

require "fileutils"
require "tmpdir"

require "test_helper"
require "sesam/sequel"

# A SequelStore on a primary and its read replica (`servers:` with a
# read_only), which Sequel sends every read outside a transaction's lock
# to: what the store reads is the primary's, or a password just changed,
# a session just ended and a key just withdrawn would still pass until
# the replica has caught up, and a row just written would not be found
# in its own transaction.
class SequelStoreReplicaTest < Minitest::Test
    def setup
        @dir = Dir.mktmpdir("sesam-replica")
        %w[primary replica].each { |name| migrated(name) }
        @db = Sequel.sqlite(path("primary"), servers: { read_only: {
                                database: path("replica")
                            } })
        @store = Sesam::SequelStore.new(@db)
        @users = Sesam::Users.new(@store)
    end

    def teardown
        @db.disconnect
        FileUtils.remove_entry(@dir)
    end

    def test_what_is_written_is_read_at_once
        @users.add("alice")
        assert_equal [true, 1, ["alice"]],
                     [@users.exists?("alice"), @store.count(:users),
                      @store.all(:users).map { it[:name] }]
    end

    def test_what_is_written_is_read_in_its_transaction
        @users.add("alice")
        app = Sesam::Totps.new(@store).enrol("alice", "sealed")
        assert_equal "alice", app.user
    end

    def test_a_key_withdrawn_names_no_one
        @users.add("alice")
        key = @users.key("alice")
        @users.unkey("alice", @store.first(:user_keys)[:id])
        assert_nil @users.key_owner(key)
    end

    private

    def path(name) = File.join(@dir, "#{name}.db")

    def migrated(name)
        db = Sequel.sqlite(path(name))
        Sesam.migrate(db)
        db.disconnect
    end
end
