# frozen_string_literal: true

require "test_helper"
require "sesam/web"

# A write waiting for its transaction's commit (Output#committed), a
# sign-in's cookie, is taken back where that transaction keeps nothing
# (Store#after_rollback), on the store SESAM_STORE names: an answer made
# later, inside another transaction still open around it, carries none.
class OutputRolledBackTest < Minitest::Test
    def setup
        @store = TestStore.fresh
        @output = Sesam::Web::Output.new
    end

    def test_a_write_its_transaction_rolled_back_reaches_no_answer
        @store.transaction do
            signed_in
            @store.rollback!
        end
        headers = {}
        @store.transaction { @output.applied!(headers) }
        assert_equal [{}, 0], [headers, @output.pending]
    end

    private

    # A sign-in's cookie, waiting for the commit of the store's
    # transaction.
    def signed_in
        @output.committed(@store) do
            @output.cookie("__Host-sesam_session", { value: "signed" })
        end
    end
end
