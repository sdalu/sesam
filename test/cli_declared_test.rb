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

    # One of sesam's options is never taken over unsaid.
    def test_an_option_there_already_is_an_error
        [[:print, "--printer NAME"], [:days, "--for DAYS"],
         [:out, "--json FILE"], [:how, "--help TOPIC"], [:how, "-h"],
         [:none, "--[no-]print"]].each do |key, switch|
            failed = assert_raises(Sesam::CLI::Error, switch) do
                Class.new(AppUsers) { option "add", key, switch }
            end
            assert_match(/there already/, failed.message)
        end
    end
end
