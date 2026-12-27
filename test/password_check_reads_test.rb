# frozen_string_literal: true

require "delegate"

require "test_helper"

# A password check reads the store once, by the name's key, for the
# row (its name and hash together), and does one scrypt check, real or
# decoy: a known name and an unknown one read alike. A hash of an older
# cost is rewritten at the next right password.
class PasswordCheckReadsTest < Minitest::Test
    GIVEN = "a long enough password"

    # A store whose reads are counted, each as [call, table].
    class Spy < SimpleDelegator
        attr_reader :reads

        def initialize(store)
            super
            @reads = []
        end

        %i[first all count].each do |read|
            define_method(read) do |table, *rest, **equal|
                @reads << [read, table]
                __getobj__.public_send(read, table, *rest, **equal)
            end
        end
    end

    def setup
        @store = TestStore.fresh
        Sesam::Users.new(@store).add("alice")
        Sesam::Users.new(@store).password!("alice", GIVEN)
    end

    def reads_for(name)
        spy = Spy.new(@store)
        Sesam::Users.new(spy).password_match?(name, GIVEN)
        spy.reads
    end

    def test_a_known_and_an_unknown_name_read_alike
        known = reads_for("Alice")
        assert_equal [%i[first users]], known, "a known name read more"
        assert_equal known, reads_for("nobody"),
                     "an unknown name read otherwise than a known one"
    end

    def older
        older = Sesam::Password.digest(GIVEN, cost: { N: 2**10, r: 8, p: 1 })
        @store.update(:users, { password: older }, name: "alice")
        older
    end

    def test_a_hash_of_an_older_cost_stays_at_a_wrong_password
        was = older
        refute Sesam::Users.new(@store).password_match?("alice", "not it, no")
        assert_equal was, kept, "a wrong password rewrote the hash"
    end

    def test_a_hash_of_an_older_cost_is_rewritten_at_a_right_password
        older
        users = Sesam::Users.new(@store)
        assert users.password_match?("alice", GIVEN)
        assert_equal Sesam::Password::COST.values,
                     kept.split("$")[1, 3].map(&:to_i),
                     "the hash was not rewritten at the current cost"
        assert users.password_match?("alice", GIVEN)
    end

    def kept = @store.first(:users, name: "alice")[:password]
end
