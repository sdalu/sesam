# frozen_string_literal: true

require "cli_support"

# A change kept, then a failure of what the application does after it
# (an after_commit of changed's): said as such, and what nobody was
# shown taken back.
class CLIAfterTest < Minitest::Test
    include CLISupport

    # Its notice of a change fails, once that is kept; an undoing's does
    # not.
    class Noticing < AppUsers
        class << self
            attr_accessor :failure
        end

        UNDOING = ["uninvite", "key remove"].freeze

        private

        def changed(change, store)
            super
            return if UNDOING.include?(change.command)
            failure = self.class.failure
            store.after_commit { raise failure }
        end
    end

    def setup
        super
        Noticing.failure = RuntimeError.new("the notice")
    end

    def test_an_invitation_is_withdrawn
        [%w[invite alice], %w[add carol]].each do |words|
            assert_equal 1, cli(*words, klass: Noticing)
            assert_match(/not handed over \(the notice\), and is with/, err)
            assert_empty out
        end
        assert_equal [0, "carol"],
                     [@store.count(:invites), @users.named("carol")]
    end

    def test_a_key_is_removed
        assert_equal 1, cli("key", "add", "alice", klass: Noticing)
        assert_match(/not shown \(the notice\), and is removed/, err)
        assert_empty @users.keys_of("alice")
    end

    # What cannot be undone is said to be done.
    def test_a_user_removed_is_said_so
        assert_equal 1, cli("remove", "alice", klass: Noticing)
        assert_match(/the change is kept, .* failed: the notice/, err)
        assert_nil @users.named("alice")
    end

    def test_an_interrupt_takes_back_too
        Noticing.failure = Interrupt
        assert_equal 130, cli("invite", "alice", klass: Noticing)
        assert_equal 130, cli("key", "add", "alice", klass: Noticing)
        left = %i[invites user_keys].map { @store.count(it) }
        assert_equal [0, 0], left
    end

    # Undone in the transaction, there is nothing to take back, nor to
    # tell.
    def test_a_change_refused_is_told_no_undoing
        klass = Class.new(AppUsers) do
            define_method(:changed) do |change, store|
                super(change, store)
                raise Sesam::CLI::Error, "no" if change.command == "invite"
            end
        end
        assert_equal 1, cli("invite", "alice", klass:)
        assert_equal "app user: no\n", err
        assert_equal %w[invite], changes.map(&:first)
    end
end
