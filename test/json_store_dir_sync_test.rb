# frozen_string_literal: true

require "minitest/mock"

require "json_store_support"

# JsonStore's write once its rename has landed: the directory's fsync
# is a durability hint, and a directory refusing it loses no write.
class JsonStoreDirSyncTest < Minitest::Test
    include JsonStoreSupport

    # The transaction is kept: nothing raised, its commit hooks run.
    def test_a_failing_directory_fsync_after_the_rename_keeps_the_write
        ran = []
        File.stub(:open, failing_directory_fsync) do
            @store.transaction do
                @store.insert(:users, { name: "a" })
                @store.after_commit { ran << :commit }
                @store.after_rollback { ran << :rollback }
            end
        end
        assert_equal [[:commit], 1], [ran, @store.count(:users)]
    end

    private

    # File.open, but the directory's own handle fails its fsync.
    def failing_directory_fsync
        open = File.method(:open)
        lambda do |name, *args, **opts, &block|
            next open.call(name, *args, **opts, &block) unless name == @dir
            block.call(Object.new.tap do |dir|
                def dir.fsync = raise(Errno::EACCES, "directory")
            end)
        end
    end
end
