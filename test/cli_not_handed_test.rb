# frozen_string_literal: true

require "cli_support"

# An invitation that could not be handed over: withdrawn, whatever the
# application then says, its user kept.
class CLINotHandedTest < Minitest::Test
    include CLISupport

    # Its deliver fails as `failure` says.
    class Failing < AppUsers
        class << self
            attr_accessor :failure
        end

        private

        def deliver(*) = raise(self.class.failure)
    end

    # Its audit refuses the withdrawal.
    class Refusing < Failing
        private

        def changed(change, store)
            super
            raise IOError, "the audit" if change.command == "uninvite"
        end
    end

    class Without < Failing
        without "uninvite"
    end

    def test_one_not_handed_over_is_withdrawn_its_user_kept
        Failing.failure = IOError.new("no mail server")
        assert_equal 1, cli("add", "carol", klass: Failing)
        assert_match(/not handed over \(no mail server\), and is with/, err)
        assert_empty out
        assert_equal [0, "carol"],
                     [@store.count(:invites), @users.named("carol")]
        assert_equal [%w[add carol], %w[uninvite carol]], changes
    end

    # Told as what it is, and done though the audit refuses it, or the
    # application has no such command.
    def test_the_withdrawal_stands_whatever_the_application_says
        [Refusing, Without].each do |klass|
            klass.failure = IOError.new("no mail server")
            assert_equal 1, cli("invite", "alice", klass:)
            assert_match(/no mail server/, err)
            assert_equal 0, @store.count(:invites)
        end
        assert_equal %w[invite uninvite] * 2, changes.map(&:first)
    end

    def test_an_interrupt_withdraws_it_too
        Failing.failure = Interrupt
        assert_equal 130, cli("invite", "alice", klass: Failing)
        assert_equal 0, @store.count(:invites)
    end
end
