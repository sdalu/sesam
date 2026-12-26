# frozen_string_literal: true

require "open3"

require "test_helper"

# Sequel is the host's to bring: sesam alone never loads it, and
# sesam/sequel says so when it is missing.
class SequelTest < Minitest::Test
    # A JsonStore written, then a newer document refused, and Sequel
    # still not loaded: a reference reached only on use would load it.
    JSON_ONLY = <<~RUBY
        require "sesam"
        require "tmpdir"
        Dir.mktmpdir do |dir|
            path = File.join(dir, "users.json")
            store = Sesam::JsonStore.new(path)
            Sesam::Users.new(store).add("alice")
            File.write(path, '{"sesam": 99}')
            begin
                store.count(:users)
            rescue Sesam::TooNew
                print defined?(::Sequel).inspect
            end
        end
    RUBY

    def test_sesam_alone_never_loads_sequel
        out, err, = Open3.capture3(RbConfig.ruby, "-Ilib", "-e", JSON_ONLY)
        assert_equal "nil", out, err
    end

    def test_without_sequel_the_require_says_so
        hide = <<~RUBY
            module Kernel
                alias_method :was, :require
                def require(n) = n == "sequel" ? raise(LoadError, n) : was(n)
            end
            require "sesam/sequel"
        RUBY
        _, err, = Open3.capture3(RbConfig.ruby, "-Ilib", "-e", hide)
        assert_match(/needs the sequel gem/, err)
    end
end
