# frozen_string_literal: true

require "open3"
require "rbconfig"

require "json_store_support"

# The scratch directory an example keeps a JsonStore in is its maker's
# to remove: a process forked from it (a server's worker) that exits
# leaves the store to the others.
class ExampleScratchTest < Minitest::Test
    include JsonStoreSupport

    ROOT = File.expand_path("..", __dir__)

    # A store made, a child that forks and exits, its at_exit blocks
    # run, then whether the store still writes.
    SCRIPT = <<~RUBY
        require_relative "examples/support"
        store = SesamExample.scratch
        store.insert(:users, { name: "ann" })
        Process.wait(fork { exit })
        puts store.insert(:users, { name: "bob" }).inspect
    RUBY

    def test_a_child_s_exit_leaves_the_store_to_its_maker
        env = { "TMPDIR" => @dir, "SESAM_EXAMPLE" => "1" }
        out, status = Open3.capture2e(env, RbConfig.ruby, "-Ilib", "-e",
                                      SCRIPT, chdir: ROOT)
        assert_equal ["nil\n", true], [out, status.success?]
        assert_empty Dir.children(@dir), "its maker left it"
    end
end
