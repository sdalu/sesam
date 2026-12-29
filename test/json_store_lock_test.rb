# frozen_string_literal: true

require "minitest/mock"

require "json_store_support"

# JsonStore's lock file, PATH.lock, made with the document's access, so
# that whoever the document is shared with can lock it too: its mode
# whatever the umask, its group, its owner where root makes it. One
# there already is left as it is.
class JsonStoreLockTest < Minitest::Test
    include JsonStoreSupport

    def setup
        super
        @store.insert(:users, { name: "a" })
        @lock = "#{@path}.lock"
    end

    def test_a_lock_is_made_with_the_document_s_mode
        assert_equal 0o660, made_beside(0o660)
    end

    def test_the_umask_does_not_narrow_it
        was = File.umask(0o077)
        assert_equal 0o660, made_beside(0o660)
    ensure
        File.umask(was)
    end

    # A document its owner alone reads is still rewritten by them: the
    # lock is always theirs to open.
    def test_its_owner_can_always_open_it
        assert_equal 0o640, made_beside(0o440)
        assert_equal 1, @store.count(:users)
    end

    def test_a_lock_beside_no_document_is_private
        File.unlink(@path, @lock)
        assert_equal 0, @store.count(:users)
        assert_equal 0o600, mode(@lock)
    end

    def test_a_lock_there_already_is_left_as_it_is
        File.chmod(0o640, @lock)
        File.chmod(0o660, @path)
        @store.insert(:users, { name: "b" })
        assert_equal 0o640, mode(@lock)
    end

    # As root makes it: the document's group, one of this process's
    # other than the one a new file gets here.
    def test_root_gives_it_the_document_s_group
        group = (Process.groups - [File.stat(@lock).gid]).first
        skip "this process is in one group alone" unless group
        File.chown(nil, group, @path)
        Process.stub(:euid, 0) { made_beside(0o660) }
        assert_equal group, File.stat(@lock).gid
    end

    private

    # The mode of the lock a read makes beside a document of `mode`.
    def made_beside(mode)
        File.unlink(@lock)
        File.chmod(mode, @path)
        assert_equal 1, @store.count(:users)
        mode(@lock)
    end

    def mode(path) = File.stat(path).mode & 0o7777
end
