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

    # sesam/sequel required where `require "sequel"` gives a Sequel
    # older than the least one.
    OLDER = <<~RUBY
        module Kernel
            alias_method :was, :require
            def require(n)
                return was(n) unless n == "sequel"
                Object.const_set(:Sequel, Module.new) unless defined?(::Sequel)
                Sequel.const_set(:VERSION, "5.99.0")
                true
            end
        end
        require "sesam/sequel"
    RUBY

    # An older Sequel is refused at the require, naming the least one:
    # the store counts on what it has (after_commit's :savepoint, from
    # 5.20), and the suite runs on the 5.100 line alone.
    def test_an_older_sequel_is_refused
        _, err, = Open3.capture3(RbConfig.ruby, "-Ilib", "-e", OLDER)
        assert_match(/needs sequel 5\.100 or later, not 5\.99\.0/, err)
    end

    def test_the_sequel_run_here_is_taken
        assert_operator Gem::Version.new(Sequel::VERSION), :>=,
                        Gem::Version.new(Sesam::SEQUEL_LEAST)
    end
end
