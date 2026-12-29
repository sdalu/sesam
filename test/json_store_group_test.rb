# frozen_string_literal: true

require "minitest/mock"

require "json_store_support"

# A JsonStore's document shared through a group: a new file takes its
# directory's group or its writer's, so a rewrite, and the lock made
# beside it, are given the document's; and no other group is ever let
# in, not even while the file is made.
class JsonStoreGroupTest < Minitest::Test
    include JsonStoreSupport

    # What a file's group may do to it.
    SHARED = 0o060

    def setup
        super
        @store.insert(:users, { name: "a" })
        @lock = "#{@path}.lock"
        @seen = []
    end

    def test_a_rewrite_keeps_the_group
        group = shared
        @store.insert(:users, { name: "b" })
        assert_equal [group, 0o660], access(@path)
    end

    def test_a_lock_is_given_the_document_s_group
        group = shared
        File.unlink(@lock)
        @store.count(:users)
        assert_equal [group, 0o660], access(@lock)
    end

    # An account that is no member of it: its new files' own group is
    # given nothing, on the document and the lock.
    def test_where_the_group_cannot_be_given_no_group_is_let_in
        shared
        File.unlink(@lock)
        opening(refused: true) { @store.insert(:users, { name: "b" }) }
        assert_equal([0o600, 0o600], [@path, @lock].map { access(it).last })
        assert_equal 2, @store.count(:users)
    end

    def test_a_group_a_file_is_of_already_is_not_asked_for
        File.chmod(0o660, @path)
        opening(refused: true) { @store.insert(:users, { name: "b" }) }
        assert_equal 0o660, access(@path).last
    end

    # Each time its access changes, root writing or not: a file of
    # another group than the document's has nothing for it.
    [0, 1000].each do |uid|
        define_method(:"test_no_other_group_is_let_in_meanwhile_#{uid}") do
            group = shared
            File.unlink(@lock)
            Process.stub(:euid, uid) do
                opening { @store.insert(:users, { name: "b" }) }
            end
            others = @seen.reject { it[0] == group }
            assert_empty(others.select { it[1].anybits?(SHARED) })
            assert_equal([[group, 0o660]] * 2,
                         [@path, @lock].map { access(it) })
        end
    end

    private

    # The document given to a group of this process's other than its
    # own, 0660: that group.
    def shared
        group = (Process.groups - [File.stat(@path).gid]).first
        skip "this process is in one group alone" unless group
        File.chown(nil, group, @path)
        File.chmod(0o660, @path)
        group
    end

    # The group and mode of `path`.
    def access(path)
        stat = File.stat(path)
        [stat.gid, stat.mode & 0o7777]
    end

    # The block, each file it opens noting its access once changed, or
    # refusing to change group.
    def opening(refused: false, &)
        real = File.method(:open)
        watched = method(refused ? :refusing : :noting)
        opened = lambda do |*args, &run|
            real.call(*args) { |file| run.call(watched.call(file)) }
        end
        File.stub(:open, opened, &)
    end

    def refusing(file)
        file.define_singleton_method(:chown) { |*| raise Errno::EPERM }
        file
    end

    def noting(file)
        seen = @seen
        %i[chown chmod].each do |call|
            file.define_singleton_method(call) do |*args|
                super(*args)
                seen << [stat.gid, stat.mode & 0o7777]
            end
        end
        file
    end
end
