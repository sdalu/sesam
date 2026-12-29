# frozen_string_literal: true

require "cli_support"

# What an application adds to sesam's command, leaves out of it and
# refuses through it.
class CLIExtendedTest < Minitest::Test
    include CLISupport

    # Emails kept in `known` by an option of its own, a command of its
    # own, and no LAN.
    class House < AppUsers
        class Full < StandardError; end

        option "add", :email, "--email ADDRESS", "where they are mailed"
        command "log", "[NAME]", does: "what was changed", reads: true,
                                 options: { last: ["--last N", Integer] }
        without "address", "app remove"

        private

        def changed(change, store)
            super
            email = change.options[:email] or return
            raise Full, "no room for #{email}" if email == "full@x"
            store.rollback! if email == "undone@x"
            known[change.user] = email
        end

        def log(call)
            report({ last: call.options[:last], who: call.name }) do |view|
                view.paint("nothing", :none)
            end
        end

        def refusals = [Full]
    end

    def test_an_option_of_the_application_s_is_kept_with_the_change
        assert_equal 0, cli("add", "carol", "--email", "c@x", klass: House)
        assert_equal({ "carol" => "c@x" }, @known)
        assert_match(/sent to c@x/, out)
    end

    # Raising or rolling back, it undoes the change.
    def test_what_the_application_refuses_is_not_made
        assert_equal 1, cli("add", "carol", "--email", "full@x", klass: House)
        assert_equal "app user: no room for full@x\n", err
        assert_equal 1, cli("add", "dave", "--email", "undone@x", klass: House)
        assert_match(/refused by the application: nothing changed/, err)
        assert_equal %w[alice], @users.names
        assert_empty @sent
    end

    def test_a_failure_it_does_not_name_is_raised
        klass = Class.new(AppUsers) do
            define_method(:changed) { |*| raise IOError, "the audit" }
        end
        assert_raises(IOError) { cli("add", "carol", klass:) }
        assert_nil @users.named("carol")
    end

    def test_a_command_of_its_own
        assert_equal 0, cli("log", "ALICE", "--last", "5", "--json",
                            klass: House)
        assert_equal({ "last" => 5, "who" => "alice" }, json)
        cli("help", klass: House)
        assert_match(/^  log \[NAME\] +what was changed$/, out)
    end

    def test_commands_left_out
        [%w[address list], %w[app remove alice]].each do |words|
            assert_equal 2, cli(*words, klass: House), words.join(" ")
        end
        cli("help", klass: House)
        refute_match(/^  (address|app)/, out)
        assert_equal 0, cli("address", "list")
    end

    def test_what_is_not_there_is_an_error
        assert_raises(Sesam::CLI::Error) do
            Class.new(AppUsers) { option "ad", :x, "--x" }
        end
        assert_raises(Sesam::CLI::Error) do
            Class.new(AppUsers) { without "adresses" }
        end
    end

    # A method of the application's never stands in for sesam's, its
    # modules' neither: sesam's commands would call it for theirs.
    def test_a_name_of_sesam_s_own_is_refused
        helper = Module.new { def sent = "theirs" }
        { "said" => Class.new(AppUsers) { attr_accessor :said },
          "sent" => Class.new(AppUsers) { include helper } }
            .each do |name, klass|
            failed = assert_raises(Sesam::CLI::Error) { cli("list", klass:) }
            assert_match(/ #{name}: sesam's own/, failed.message)
        end
    end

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

    # A command of sesam's may be the application's to perform.
    def test_a_command_of_sesam_s_performed_otherwise
        klass = Class.new(AppUsers) do
            define_method(:list) { |_call| report([]) { "theirs" } }
        end
        assert_equal [0, "theirs\n"], [cli("list", klass:), out]
    end

    # Opened as the application says, told whether the command reads.
    def test_the_store_opened_by_the_application
        reads = []
        store = @store
        klass = Class.new(AppUsers) do
            define_method(:opened) do |command, &block|
                (reads << command.reads) && block.call(store)
            end
        end
        cli("list", klass:)
        cli("remove", "alice", klass:)
        assert_equal [true, false], reads
    end

    def test_a_callable_store
        yielding = AppUsers.new(store: ->(&block) { block.call(@store) },
                                out: @out = StringIO.new)
        yielding.known = {}
        assert_equal 0, yielding.run(%w[list])
        silent = AppUsers.new(store: -> { @store }, err: @err = StringIO.new)
        assert_equal 1, silent.run(%w[list])
        assert_match(/the store was not opened/, err)
    end
end
