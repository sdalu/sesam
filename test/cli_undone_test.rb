# frozen_string_literal: true

require "cli_support"

# What a command that failed says of the change it made: kept, undone, or
# not undone, for a command of the application's as for sesam's.
class CLIUndoneTest < Minitest::Test
    include CLISupport

    # Written, then failing as it is flushed: a pipe closed.
    class Closed < StringIO
        def flush = raise(Errno::EPIPE)
    end

    # A program by the name of its label, its key shown once; its notice
    # of each change fails where `failing` says its command.
    class Programs < AppUsers
        command "program add", "LABEL", does: "a program's key"

        class << self
            attr_accessor :failing, :meanwhile
        end

        private

        def program_add(call)
            name = "program-#{call.operands.first}"
            shown_or(-> { gone(call, name) }) do
                key = change(call, name) do |user|
                    users(call.store).add(user)
                    users(call.store).key(user)
                end
                self.class.meanwhile&.call(name)
                report({ key: }) { key }
            end
        end

        def gone(call, name)
            taken_back(call, name, command: "program remove") do |user|
                users(call.store).remove(user)
            end
        end

        def changed(change, store)
            super
            return unless self.class.failing.include?(change.command)
            store.after_commit { raise "the notice" }
        end
    end

    def setup
        super
        Programs.failing = []
        Programs.meanwhile = nil
    end

    # The one there before is not this run's to remove.
    def test_a_name_taken_is_left_as_it_was
        assert_equal 0, program
        assert_equal 1, program
        assert_match(/program-backup exists already/, err)
        assert_equal 1, @users.keys_of("program-backup").size
        assert_equal [["program add", "program-backup"]], changes
    end

    def test_one_removed_meanwhile_is_not_undone
        Programs.meanwhile = lambda do |name|
            @users.remove(name)
            raise Sesam::CLI::Error, "too late"
        end
        assert_equal 1, program
        assert_equal "app user: too late\n", err
        assert_equal ["program add"], changes.map(&:first)
    end

    def test_a_change_undone_is_not_said_to_be_kept
        Programs.failing = ["program add"]
        assert_equal 1, program
        assert_match(/failed: the notice; the change is undone/, err)
        assert_equal %w[alice], @users.names
    end

    # The undoing kept, and its own notice failing: the first failure is
    # what is said.
    def test_an_undoing_whose_notice_fails_is_done
        Programs.failing = ["program remove"]
        assert_equal 1, closed("program", "add", "backup", klass: Programs)
        assert_equal "app user: Broken pipe\n", err
        assert_equal %w[alice], @users.names
    end

    def test_a_change_not_printed_is_said_to_be_kept
        [%w[lock alice], %w[unlock alice], %w[signout alice],
         %w[remove alice]].each do |words|
            assert_equal 1, closed(*words)
            assert_equal "app user: the change is kept, but was not " \
                         "printed: Broken pipe\n", err, words.join(" ")
        end
        assert_empty @users.names
    end

    # Mailed: its link works.
    def test_an_invitation_mailed_is_said_to_be_kept
        @known["alice"] = "alice@example.org"
        assert_equal 1, closed("invite", "alice")
        assert_match(/the change is kept, but was not printed/, err)
        assert_equal 1, @store.count(:invites)
    end

    def test_what_changed_nothing_is_not
        [%w[unlock alice], %w[uninvite alice], %w[list]].each do |words|
            assert_equal 1, closed(*words)
            assert_equal "app user: Broken pipe\n", err
        end
    end

    def test_a_link_or_a_key_not_printed_is_said_to_be_gone
        assert_equal 1, closed("invite", "alice")
        assert_match(/handed over \(Broken pipe\), and is withdrawn/, err)
        assert_equal 1, closed("key", "add", "alice")
        assert_match(/not shown \(Broken pipe\), and is removed/, err)
    end

    # A store that no longer writes as the change is undone.
    def test_an_undoing_that_fails_is_said_after_why
        { %w[invite alice] => :withdraw_invitation,
          %w[program add backup] => :remove }.each do |words, call|
            klass = stuck(call)
            assert_equal 1, closed(*words, klass:)
            first, second = err.lines
            assert_match(/the change is kept, .*Broken pipe/, first)
            refute_match(/withdrawn|undone/, first)
            assert_match(/undoing it failed \(database is locked\)/, second)
        end
        assert_equal [1, 1], [@store.count(:invites), @store.count(:user_keys)]
    end

    # Said for an interrupt too, and once.
    def test_an_undoing_that_fails_is_said_as_it_is_interrupted
        Programs.meanwhile = ->(_) { raise Interrupt }
        command = command(stuck(:remove), StringIO.new)
        assert_equal 130, command.run(%w[program add backup])
        assert_match(/undoing it failed/, err)
        @err.truncate(0)
        assert_equal 1, command.run(%w[show nobody])
        refute_match(/undoing|kept/, err)
    end

    private

    def program = cli("program", "add", "backup", klass: Programs)

    # Programs, whose users refuse `call`.
    def stuck(call)
        Class.new(Programs) do
            self.failing = []
            self.meanwhile = Programs.meanwhile
            refused = ->(*) { raise Sesam::Error, "database is locked" }
            define_method(:users) do |store|
                super(store).tap { it.define_singleton_method(call, refused) }
            end
            # A test's own way in, which own! refuses an application.
            define_singleton_method(:own!) { nil }
        end
    end

    def closed(*, klass: AppUsers) = command(klass, Closed.new).run([*])

    def command(klass, output)
        made = klass.new(store: @store, program: "app user", out: output,
                         err: @err = StringIO.new)
        made.mailbox = @sent
        made.told = @told
        made.known = @known
        made
    end
end
