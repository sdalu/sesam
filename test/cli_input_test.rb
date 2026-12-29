# frozen_string_literal: true

require "minitest/mock"

require "cli_support"

# What is typed and given: a password's prompt left, bytes read as the
# text they are whatever the locale, and the options sesam does not
# have.
class CLIInputTest < Minitest::Test
    include CLISupport

    NEW = "another long password"

    class Typed < StringIO
        def tty? = true
    end

    # ^D at a prompt answers nil: nothing typed is not --remove.
    def test_a_prompt_left_changes_nothing
        [[nil, nil], [NEW, nil], [nil, NEW]].each do |typed|
            assert_equal 1, typing(typed), typed.inspect
            assert_match(/nothing typed/, @err.string)
        end
        assert @users.password_match?("alice", PASSWORD)
        assert_empty @told
    end

    # LC_ALL=C hands bytes over as ASCII; a Latin-1 locale, its own.
    def test_text_is_utf_8_whatever_the_locale
        said = "clé de Zoë"
        [said.dup.force_encoding("US-ASCII"), said.encode("ISO-8859-1"),
         said].each_with_index do |label, at|
            assert_equal 0, cli("key", "add", "alice", "--label", label)
            assert_equal said, @users.keys_of("alice")[at].label
        end
        secret = "un mot de passe à moi"
        cli("password", "alice", "--stdin",
            input: "#{secret}\n".force_encoding("US-ASCII"))
        assert @users.password_match?("alice", secret)
    end

    def test_bytes_that_are_no_text_are_refused
        assert_equal 2, cli("show", "\xFF")
        assert_match(/no text/, err)
        assert_equal 1, cli("password", "alice", "--stdin", input: "\xFF" * 20)
    end

    # OptionParser's own would exit the program.
    def test_only_the_options_said
        %w[--version -v --he --pri --bash-completion-bash].each do |option|
            assert_equal 2, cli("invite", "alice", option), option
            assert_match(/invalid option/, err)
        end
        assert_equal 0, @store.count(:invites)
    end

    def test_past_two_dashes_all_is_an_operand
        %w[--json -h].each do |word|
            assert_equal 1, cli("key", "remove", "alice", "--", word)
            assert_match(/#{word}/, err)
            assert_empty out
        end
    end

    private

    def typing(typed)
        @out, @err = Array.new(2) { StringIO.new }
        command = AppUsers.new(store: @store, out: @out, err: @err,
                               input: Typed.new)
        command.told = @told
        terminal = Object.new
        terminal.define_singleton_method(:getpass) { |_| typed.shift }
        IO.stub(:console, terminal) { command.run(%w[password alice]) }
    end
end
