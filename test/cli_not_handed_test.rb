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

    # A mail's object holds the link: never said, and no answer that it
    # was handed over.
    def test_an_answer_that_says_nothing_is_no_hand_over
        mail = Struct.new(:link) { def to_s = "open #{link}" }
        klass = Class.new(AppUsers) do
            define_method(:deliver) { |made, _| mail.new(made.link) }
        end
        assert_equal 1, cli("invite", "alice", klass:)
        assert_match(/deliver answered a \S+, not an address nor true/, err)
        refute_match(%r{open|https://}, out + err)
        assert_equal 0, @store.count(:invites)
    end

    # An undoing is told with no option: --email is not the
    # withdrawal's.
    def test_the_withdrawal_is_told_without_the_options
        Failing.failure = IOError.new("no mail server")
        cli("invite", "alice", "--for", "2h", klass: Failing)
        options = @told.map { |told, _| told.options }
        assert_equal [{ for: "2h" }, {}], options
    end

    # The statement a database refused holds the link.
    def test_a_database_s_statement_is_not_said
        klass = Class.new(AppUsers) do
            define_method(:deliver) do |made, _|
                Sequel.sqlite[:outbox].insert(body: made.link)
            end
        end
        assert_equal 1, cli("invite", "alice", klass:)
        assert_match(/not handed over \(.*no such table: outbox/, err)
        refute_match(/INSERT|https:/, err)
    end

    # Another issued meanwhile withdrew it: nothing of it to undo.
    def test_one_withdrawn_already_is_told_once
        users = @users
        klass = Class.new(AppUsers) do
            define_method(:deliver) do |*|
                users.invite("alice") && raise("slow")
            end
        end
        assert_equal 1, cli("invite", "alice", klass:)
        refute_match(/is withdrawn/, err)
        assert_equal [%w[invite], 1], [changes.map(&:first),
                                       @store.count(:invites)]
    end

    def test_an_empty_address_is_no_hand_over
        klass = Class.new(AppUsers) { define_method(:deliver) { |*| " " } }
        assert_equal 1, cli("invite", "alice", klass:)
        assert_match(/an empty address/, err)
    end

    # As a mailer answers that has sent nothing.
    def test_false_is_no_hand_over
        klass = Class.new(AppUsers) { define_method(:deliver) { |*| false } }
        assert_equal 1, cli("invite", "alice", klass:)
        assert_match(/deliver answered false, not an address/, err)
        assert_equal ["", 0], [out, @store.count(:invites)]
    end

    def test_true_says_it_was_handed_over
        klass = Class.new(AppUsers) { define_method(:deliver) { |*| true } }
        assert_equal 0, cli("invite", "alice", klass:)
        assert_match(/\Aalice's invitation sent, open until/, out)
        assert_equal 1, @store.count(:invites)
    end

    def test_an_interrupt_withdraws_it_too
        Failing.failure = Interrupt
        assert_equal 130, cli("invite", "alice", klass: Failing)
        assert_equal 0, @store.count(:invites)
    end
end
