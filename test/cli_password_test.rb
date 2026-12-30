# frozen_string_literal: true

require "minitest/mock"

require "cli_support"

# A password set from the command: typed twice unseen, or a line of
# standard input, never an argument; its user signed out.
class CLIPasswordTest < Minitest::Test
    include CLISupport

    NEW = "another long password"

    # A terminal answering `typed`, one a time asked.
    Terminal = Struct.new(:typed, :asked) do
        def getpass(prompt)
            (self.asked ||= []) << prompt
            typed.shift
        end
    end

    # Standard input that is a terminal.
    class Typed < StringIO
        def tty? = true
    end

    def test_a_line_of_standard_input
        before = @users.gens("alice")
        assert_equal 0, cli("password", "alice", "--stdin",
                            input: "#{NEW}\nx\n")
        assert @users.password_match?("alice", NEW)
        refute_equal before.sessions, @users.gens("alice").sessions
        [out, err, @told.inspect].each { refute_includes it, NEW }
    end

    def test_typed_twice
        terminal = Terminal.new([NEW, NEW])
        assert_equal 0, typed(terminal)
        assert_equal ["New password: ", "Again: "], terminal.asked
        assert @users.password_match?("alice", NEW)
    end

    def test_two_that_differ_change_nothing
        assert_equal 1, typed(Terminal.new([NEW, PASSWORD]))
        assert @users.password_match?("alice", PASSWORD)
        assert_empty @told
    end

    def test_no_terminal_says_how
        assert_equal 1, cli("password", "alice")
        assert_match(/no terminal to type it on: --stdin/, err)
    end

    def test_one_refused_changes_nothing
        ["short\n", "", "a\tlong enough one\n"].each do |input|
            assert_equal 1, cli("password", "alice", "--stdin", input:)
        end
        assert @users.password_match?("alice", PASSWORD)
        assert_empty @told
    end

    def test_removed
        assert_equal 0, cli("password", "alice", "--remove")
        refute @users.password?("alice")
        assert_equal 2, cli("password", "alice", "--remove", "--stdin")
    end

    # The slowest of it holds no lock on the store.
    def test_hashed_before_the_transaction
        held = []
        made = Sesam::Password.digest(NEW)
        spied = ->(*, **) { held << @store.in_transaction? and made }
        Sesam::Password.stub(:digest, spied) do
            cli("password", "alice", "--stdin", input: "#{NEW}\n")
        end
        assert_equal [false], held
        assert @users.password_match?("alice", NEW)
    end

    # A shell's history and ps keep an argument.
    def test_never_an_argument
        assert_equal 2, cli("password", "alice", NEW)
        assert @users.password_match?("alice", PASSWORD)
    end

    private

    def typed(terminal)
        @out, @err = Array.new(2) { StringIO.new }
        command = AppUsers.new(store: @store, program: "app user", out: @out,
                               err: @err, input: Typed.new)
        command.told = @told
        IO.stub(:console, terminal) { command.run(%w[password alice]) }
    end
end
