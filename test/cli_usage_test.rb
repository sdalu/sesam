# frozen_string_literal: true

require "open3"

require "cli_support"

# The lines not read, the help, and that nothing loads the command
# unless it is asked for.
class CLIUsageTest < Minitest::Test
    include CLISupport

    MISUSED = { [] => /say what to do/, %w[ad x] => /no command ad/,
                %w[key] => /key: which of add, list, remove/,
                %w[key drop alice] => /key: which of/,
                %w[remove] => /remove: NAME wanted/,
                %w[remove a b] => /remove: NAME wanted/,
                %w[list x] => /list: nothing wanted/,
                %w[invite alice --fro 2h] => /invalid option: --fro/ }.freeze

    def test_a_line_not_read_is_answered_with_the_usage
        MISUSED.each do |words, said|
            assert_equal 2, cli(*words), words.inspect
            assert_match said, err, words.inspect
            assert_match(/^Usage: app user/, err, words.inspect)
            assert_empty out, words.inspect
        end
    end

    def test_help_is_an_answer
        [%w[help], %w[--help], %w[-h], %w[help key], %w[invite --help],
         %w[key add -h], %w[help invite]].each do |words|
            assert_equal 0, cli(*words), words.inspect
            assert_match(/\AUsage: app user/, out, words.inspect)
        end
        assert_match(/--for DURATION/, out)
    end

    def test_help_not_written_is_a_failure
        closed = StringIO.new
        closed.define_singleton_method(:flush) { raise Errno::ENOSPC }
        command = AppUsers.new(store: @store, out: closed, err: StringIO.new)
        assert_equal 1, command.run(%w[help])
    end

    # Every command has its method, and a name in one line of the usage.
    def test_each_command_is_performed
        Sesam::CLI.commands.each_value do |command|
            assert AppUsers.private_method_defined?(command.action),
                   command.words
        end
        cli("help")
        long = out.lines.select { it.chomp.size > 90 }
        assert_empty long
    end

    def test_loaded_only_where_asked_for
        ["sesam", "sesam/sequel", "sesam/web/rack_middleware",
         "sesam/web/sinatra_extension"].each do |path|
            code = "require #{path.inspect}; " \
                   "exit !Sesam.const_defined?(:CLI, false)"
            said, status = Open3.capture2e(RbConfig.ruby, "-Ilib", "-e", code)
            assert_predicate status, :success?, "#{path}: #{said}"
        end
    end
end
