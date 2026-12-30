# frozen_string_literal: true

require "delegate"

require "web_support"

# A user removed as a proof of theirs is checked, between any two reads:
# refused as one gone, never an error of its own.
class GoneBetweenReadsTest < Minitest::Test
    include WebSupport

    # A store removing alice after its `reads`th read of a user's row.
    class Removing < SimpleDelegator
        attr_accessor :reads

        def first(table, **)
            super.tap { gone! if table == :users && !in_transaction? }
        end

        def gone!
            self.reads -= 1
            Sesam::Users.new(__getobj__).remove("alice") if reads.zero?
        end
    end

    def test_a_token_of_one_gone_is_none
        token = tokens.issue("app.email", "alice", store: @store)
        assert_includes each_removal { |store|
            tokens.read("app.email", token, store:)
        }, nil
    end

    def test_a_passkey_of_one_gone_proves_no_one
        passkeys = Sesam::Passkeys
        said = each_removal { passkeys.new(it).admitted?("alice") }
        assert_equal [true] * 3, said
        users.remove("alice")
        refute passkeys.new(@store).admitted?("alice")
    end

    private

    def tokens = session.tokens

    # The block with a store removing alice after its first read, then
    # its second...: what it answers each time, raising none.
    def each_removal
        (1..3).map do |at|
            store = Removing.new(@store)
            store.reads = at
            yield(store).tap { users.add("alice") unless users.named("alice") }
        end
    end
end
