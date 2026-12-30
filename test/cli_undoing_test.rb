# frozen_string_literal: true

require "cli_programs"

# An undoing by a call of the application's own, and one that fails.
class CLIUndoingTest < Minitest::Test
    include CLIPrograms

    # Undone by a call sesam does not see, or by none: neither said to be
    # undone nor to be kept.
    def test_an_undoing_that_says_nothing
        [->(call) { call.store.delete(:user_keys) }, ->(_) {}].each do |undo|
            assert_equal 1, cli("token", "alice", klass: tokens(undo))
            assert_match(/the notice; the change was made, .* see what/, err)
            refute_match(/is undone|is kept/, err)
        end
        assert_equal 1, @users.keys_of("alice").size
    end

    # What was changed before what is undone is kept, and what is not
    # undone with it.
    def test_only_what_is_undone_is_said_to_be
        [["alice", []], ["bruno", []], [nil, ["bruno"]]].each do |given|
            assert_equal 1, closed("several", klass: several(*given))
            assert_equal "app user: the change is kept, but was not " \
                         "printed: Broken pipe\n", err
        end
        assert_equal 1, closed("several", klass: several(nil, []))
        assert_equal "app user: Broken pipe\n", err
    end

    # By a change of its own, whose notice fails: done.
    def test_an_undoing_whose_own_notice_fails_is_done
        undo = lambda do |call|
            change(call, command: "key remove") do
                call.store.delete(:user_keys)
            end
        end
        klass = tokens(undo)
        klass.failing << "key remove"
        assert_equal 1, cli("token", "alice", klass:)
        assert_match(/the notice; the change is undone$/, err)
        assert_empty @users.keys_of("alice")
    end

    # A change of the application's to who is no user of sesam's.
    def test_one_for_no_user_is_taken_back
        gone = []
        klass = guests { gone << it }
        assert_equal 1, cli("guest", klass:)
        assert_equal ["g"], gone
        assert_match(/is undone/, err)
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

    # Programs, with a key that `undo` undoes, its notice failing.
    def tokens(undo)
        Class.new(Programs) do
            self.failing = ["token"]
            command "token", "NAME", does: "a key"
            define_method(:token) do |call|
                shown_or(-> { instance_exec(call, &undo) }) do
                    change(call) { users(call.store).key(it) }
                end
            end
        end
    end

    # Programs, changing `before`, then `others` and alice, whose change
    # is taken back.
    def several(before, others)
        inside = [*others, "alice"]
        performing("several") do |call|
            change(call, before) { 1 } if before
            undo = -> { taken_back(call, "alice", command: "x") { 1 } }
            shown_or(undo) do
                inside.each { |user| change(call, user) { 1 } }
                report({}) { "done" }
            end
        end
    end

    # Programs, with one for who is no user, its notice failing; `undone`
    # takes it back.
    def guests(&)
        klass = performing("guest") do |call|
            undo = -> { taken_back(call, "g", command: "x", &) }
            shown_or(undo) { change(call, "g") { 1 } }
        end
        klass.failing << "guest"
        klass
    end

    # Programs, `word` a command performed by `body`.
    def performing(word, &)
        Class.new(Programs) do
            self.failing = []
            command word, does: "x"
            define_method(word, &)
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
