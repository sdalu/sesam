# frozen_string_literal: true

require "cli_programs"

# An undoing by a call of the application's own, and one that fails.
class CLIUndoingTest < Minitest::Test
    include CLIPrograms

    # Undone by a call of its own, told to no one; and what was changed
    # before what is undone is kept.
    def test_an_undoing_of_its_own
        Programs.failing = ["token"]
        assert_equal 1, cli("token", "alice", klass: tokens)
        assert_match(/the change is undone/, err)
        assert_equal 1, cli("token", "alice", klass: tokens(first: "lock"))
        assert_match(/the change is kept/, err)
        assert_empty @users.keys_of("alice")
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

    # Programs, with a key undone by the store's own call; `first`, a
    # change before it.
    def tokens(first: nil)
        Class.new(Programs) do
            self.failing = ["token"]
            command "token", "NAME", does: "a key"
            define_method(:token) do |call|
                change(call, command: first) { 0 } if first
                shown_or(-> { call.store.delete(:user_keys) }) do
                    change(call) { users(call.store).key(it) }
                end
            end
        end
    end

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
end
