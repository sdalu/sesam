# frozen_string_literal: true

require "cli_support"

# A user added whose invitation reached no one, removed with it where
# the application says so (undelivered).
class CLIUndeliveredTest < Minitest::Test
    include CLISupport

    class Closed < StringIO
        def flush = raise(Errno::EPIPE)
    end

    # Removes them; `failing` is what its deliver does.
    class Removing < AppUsers
        class << self
            attr_accessor :failing
        end

        private

        def undelivered = :remove
        def deliver(made, _store) = self.class.failing&.call(made)
    end

    # Its audit refuses the removal.
    class Refusing < Removing
        private

        def changed(change, store)
            super
            raise IOError, "the audit" if change.command == "remove"
        end
    end

    def setup
        super
        Removing.failing = Refusing.failing = ->(_) { raise "no mail" }
    end

    def test_a_user_added_is_removed_with_it
        assert_equal 1, cli("add", "Carol", klass: Removing)
        assert_equal "app user: Carol's invitation was not handed over (no " \
                     "mail), and they are removed: add them again, or " \
                     "--print its link\n", err
        assert_equal [%w[alice], 0], [@users.names, @store.count(:invites)]
        assert_equal [%w[add Carol], %w[remove Carol]], changes
        assert_empty @told.last.first.options
    end

    def test_done_though_the_application_refuses_to_be_told
        assert_equal 1, cli("add", "carol", klass: Refusing)
        assert_match(/they are removed/, err)
        assert_equal %w[alice], @users.names
    end

    def test_an_output_closed_or_an_interrupt
        Removing.failing = nil
        command = Removing.new(store: @store, out: Closed.new,
                               err: StringIO.new)
        command.told = []
        assert_equal 1, command.run(%w[add carol])
        Removing.failing = ->(_) { raise Interrupt }
        assert_equal 130, cli("add", "carol", klass: Removing)
        assert_equal %w[alice], @users.names
    end

    # Only one this run added.
    def test_one_there_already_stays
        assert_equal 1, cli("add", "alice", klass: Removing)
        assert_match(/exists already/, err)
        assert_equal 1, cli("invite", "alice", klass: Removing)
        assert_match(/is withdrawn: invite them again/, err)
        assert_equal %w[alice], @users.names
    end

    # A mail that failed late, its link followed.
    def test_one_who_spent_it_stays
        stays { |made| @users.accept_invitation(made.link.split("#").last) }
    end

    def test_one_invited_again_meanwhile_stays
        stays { |_| @users.invite("carol") }
        assert_equal 1, @store.count(:invites)
    end

    def test_another_of_that_name_added_meanwhile_stays
        stays { |_| @users.remove("carol") && @users.add("carol") }
    end

    # A command of its own: one added, then alice invited all the same.
    class Both < Removing
        command "both", "NAME", does: "one added, then one invited"

        private

        def both(call)
            add(call)
        rescue Sesam::CLI::Error
            invite(call.with(operands: %w[alice]))
        end
    end

    # Each undoing said as it is, two in one run.
    def test_an_invitation_after_a_user_removed
        Both.failing = Removing.failing
        assert_equal 1, cli("both", "carol", klass: Both)
        assert_match(/alice's .* and is withdrawn: invite/, err)
    end

    def test_an_answer_that_is_neither_adds_no_one
        klass = Class.new(AppUsers) { define_method(:undelivered) { true } }
        assert_equal 1, cli("add", "carol", klass:)
        assert_match(/undelivered answered true, not :keep/, err)
        assert_equal %w[alice], @users.names
    end

    private

    # Carol, once the block has run as her invitation is handed over.
    def stays
        Removing.failing = ->(made) { yield(made) && raise("late") }
        assert_equal 1, cli("add", "carol", klass: Removing)
        assert_equal "carol", @users.named("carol")
        assert_match(/\(late\); it was spent, replaced or withdrawn mean/, err)
        assert_equal [%w[add carol]], changes
    end
end
