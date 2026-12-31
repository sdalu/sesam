# frozen_string_literal: true

require "minitest/mock"

require "cli_support"
require "json_store_support"

# A JSON store's file stays the application's: the command is refused to
# an account that would leave one the application may not open, and one
# that reads makes none.
class CLIFilesTest < Minitest::Test
    include JsonStoreSupport

    class Bare < Sesam::CLI
        private

        def link(token, _) = token
    end

    def test_a_command_that_reads_makes_no_document
        [%w[list], %w[show alice], %w[key list alice]].each do |words|
            assert_equal 1, ran(*words), words.join(" ")
            assert_match(/#{@path}: no such document/, @err.string)
        end
        assert_empty Dir.children(File.dirname(@path))
        assert_equal 0, ran("add", "alice")
        assert_equal 0, ran("list")
    end

    # A daily job on a mistyped path is a failure, not nothing to do.
    def test_a_sweep_of_no_document_is_refused
        assert_equal 1, ran("sessions", "sweep")
        assert_match(/#{@path}: no such document/, @err.string)
        assert_empty Dir.children(File.dirname(@path))
        ran("add", "alice")
        assert_equal 0, ran("sessions", "sweep")
    end

    # Told by the account's number alone: the suite has but its own.
    def test_another_account_s_document_is_refused
        ran("add", "alice")
        kept = File.binread(@path)
        as(Process.euid + 1) do
            [%w[list], %w[remove alice]].each do |words|
                assert_equal 1, ran(*words), words.join(" ")
                assert_match(/#{@path} is \S+'s: run this as/, @err.string)
            end
        end
        assert_equal kept, File.binread(@path)
    end

    def test_a_document_shared_by_its_group_is_not
        ran("add", "alice")
        File.chmod(0o660, @path)
        as(Process.euid + 1) { assert_equal 0, ran("list") }
    end

    # The group must write, be this account's, and its owner's: a
    # rewrite gives the document to whoever made it.
    def test_a_group_that_would_not_do_is_refused
        ran("add", "alice")
        [0o640, 0o620, 0o600].each do |mode|
            File.chmod(mode, @path)
            as(Process.euid + 1) { assert_equal 1, ran("list"), mode.to_s(8) }
        end
    end

    def test_a_group_not_of_both_is_refused
        ran("add", "alice")
        File.chmod(0o660, @path)
        refused_with(grpowned?: false)
        refused_with(gid: 2**30)
    end

    # root keeps a document its owner's, and would own a first one.
    def test_root_writes_one_there_and_makes_none_for_another
        as(0) { assert_equal 1, ran("add", "alice") }
        assert_match(/there is no document yet/, @err.string)
        refute_match(/run this as root/, @err.string)
        refute File.exist?(@path)
        ran("add", "alice")
        as(0) { assert_equal 0, ran("list") }
    end

    private

    # The command refused to another account, the document's status
    # answering `said`.
    def refused_with(said)
        kept = File.stat(@path)
        said.each do |name, value|
            kept.define_singleton_method(name) { value }
        end
        File.stub(:stat, kept) do
            as(Process.euid + 1) { assert_equal 1, ran("list") }
        end
    end

    def ran(*words)
        @out, @err = Array.new(2) { StringIO.new }
        Bare.new(store: Sesam::JsonStore.new(@path), out: @out, err: @err)
            .run(words)
    end

    def as(uid, &) = Process.stub(:euid, uid, &)
end
