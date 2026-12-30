# frozen_string_literal: true

require "cli_support"

# What a class may declare, commands and options: what would never be
# found, or would take the place of sesam's unsaid, is an error there.
class CLIDeclaredTest < Minitest::Test
    include CLISupport

    # `send` would be Ruby's to any other.
    def test_a_command_of_any_name
        klass = Class.new(AppUsers) do
            command "send", "NAMESPACE", does: "send it"
            define_method(:send) { |call| report(call.operands) { "sent" } }
        end
        assert_equal 0, cli("list", klass:)
        assert_equal 0, cli("send", "ALICE", "--json", klass:)
        assert_equal %w[ALICE], json, "a NAMESPACE was read as a user"
    end

    def test_a_command_never_found_is_an_error
        ["a b c", "", "Key add", "key  add"].each do |words|
            assert_raises(Sesam::CLI::Error, words) do
                Class.new(AppUsers) { command words, does: "x" }
            end
        end
    end

    # A hook's method is not a command's.
    def test_a_command_named_as_a_hook_is_an_error
        %w[view link details deliver changed opened refusals run].each do |word|
            assert_raises(Sesam::CLI::Error, word) do
                Class.new(AppUsers) { command word, "NAME", does: "x" }
            end
        end
    end

    # `help` is answered with the usage, whatever is declared.
    def test_a_command_never_reached_is_an_error
        ["help", "help me"].each do |words|
            assert_raises(Sesam::CLI::Error, words) do
                Class.new(AppUsers) { command words, does: "x" }
            end
        end
    end

    # "key-add" would be performed by the method of "key add", and it by
    # its own; declared anew, or once that is left out, it is not another.
    def test_a_command_performed_by_another_s_method_is_an_error
        failed = assert_raises(Sesam::CLI::Error) do
            Class.new(AppUsers) { command "key-add", "NAME", does: "x" }
        end
        assert_match(/key-add: performed as key add is/, failed.message)
        klass = Class.new(AppUsers) do
            command "key add", "NAME", does: "another"
            without "key add"
            command "key-add", "NAME", does: "x"
        end
        assert_equal "x", klass.commands["key-add"].does
    end

    # What `option` refuses, a command declared with it is refused too.
    def test_a_command_s_options_are_its_own_alone
        [{ out: ["--json FILE"] }, { host: ["-h", "--host NAME"] },
         { one: ["--to X"], two: ["--TO Y"] }].each do |options|
            assert_raises(Sesam::CLI::Error, options.inspect) do
                Class.new(AppUsers) { command "export", does: "x", options: }
            end
        end
    end

    # A text alone as OptionParser takes it; "-v" is not "--v".
    def test_options_as_optionparser_takes_them
        options = { out: "--out FILE", loud: ["-v"], verse: ["--v N"],
                    host: ["--h H"] }
        klass = Class.new(AppUsers) do
            command("export", does: "x", options:)
            option "export", :to, "--to ADDRESS"
            define_method(:export) { |call| report(call.options) { "" } }
        end
        cli(*%w[export --json --out f -v --v 1 --h x --to y], klass:)
        assert_equal({ "out" => "f", "loud" => true, "verse" => "1",
                       "host" => "x", "to" => "y" }, json)
    end

    # One of sesam's options is never taken over unsaid.
    def test_an_option_there_already_is_an_error
        [[:print, "--printer NAME"], [:days, "--for DAYS"],
         [:out, "--json FILE"], [:how, "--help TOPIC"], [:how, "-h"],
         [:none, "--[no-]print"], [:none, "--no-print"],
         [:loud, "--PRINT X"]].each do |key, switch|
            failed = assert_raises(Sesam::CLI::Error, switch) do
                Class.new(AppUsers) { option "add", key, switch }
            end
            assert_match(/there already/, failed.message)
        end
    end
end
