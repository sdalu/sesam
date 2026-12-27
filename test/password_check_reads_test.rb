# frozen_string_literal: true

require "delegate"

require "test_helper"

# A password check reads the store once, by the name's key, for the
# row (its name and hash together), and does one scrypt check, real or
# decoy: a known name and an unknown one read alike. A hash of a weaker
# cost is rewritten at the next right password, a stronger one never.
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

    # The suite's Password::COST is the least BOUNDS allow, which no
    # hash is weaker than: the cost raised above it, for a weaker hash.
    SUITE = Sesam::Password::COST
    RAISED = { **SUITE, N: SUITE[:N] * 2 }.freeze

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

    # alice's hash replaced by one at `cost`: that hash.
    def kept_at(cost)
        hash = Sesam::Password.digest(GIVEN, cost:)
        @store.update(:users, { password: hash }, name: "alice")
        hash
    end

    def test_a_weaker_hash_stays_at_a_wrong_password
        was = kept_at(SUITE)
        raised do
            refute Sesam::Users.new(@store).password_match?("alice",
                                                            "not it, no")
        end
        assert_equal was, kept, "a wrong password rewrote the hash"
    end

    def test_a_weaker_hash_is_rewritten_at_a_right_password
        kept_at(SUITE)
        users = Sesam::Users.new(@store)
        raised { assert users.password_match?("alice", GIVEN) }
        assert_equal RAISED.values, kept.split("$")[1, 3].map(&:to_i),
                     "the hash was not rewritten at the current cost"
        assert users.password_match?("alice", GIVEN)
    end

    def test_a_stronger_hash_is_not_rewritten_at_a_right_password
        was = kept_at(RAISED)
        assert Sesam::Users.new(@store).password_match?("alice", GIVEN)
        assert_equal was, kept, "a stronger hash was rewritten weaker"
    end

    def kept = @store.first(:users, name: "alice")[:password]

    # The block run with Password::COST at RAISED.
    def raised
        shipped = SUITE
        Sesam::Password.send(:remove_const, :COST)
        Sesam::Password.const_set(:COST, RAISED)
        yield
    ensure
        Sesam::Password.send(:remove_const, :COST)
        Sesam::Password.const_set(:COST, shipped)
    end
end
