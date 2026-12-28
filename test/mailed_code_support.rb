# frozen_string_literal: true

require "web_support"

# alice with a password, an application sending codes (kept in @sent)
# and asking a second proof while @asks says so: what the tests of a
# mailed code share.
module MailedCodeSupport
    include WebSupport

    def setup
        super
        @given = { second: %w[code] }
        hooked
        users.password!("alice", PASSWORD)
    end

    private

    # The application sends codes (kept in @sent) and asks a second
    # proof while @asks says so.
    def hooked
        @sent = sent = []
        hooks.define_method(:send_code) do |_ctx, name, code, why|
            sent << [name, code, why]
            true
        end
        @asks = asks = [true]
        hooks.define_method(:second_by) do |_ctx, _name, _first, usable|
            asks.first ? usable : []
        end
    end

    def signed_in_without_a_second
        @asks[0] = false
        signed_in_as_alice
    end

    def first_proof
        assert_equal 202, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
        reply.dig("data", "pending")
    end

    def request_code(pending)
        call(:post, "/session/second/code", { pending: })
    end

    def second(pending, sent, code)
        call(:post, "/session/second", { pending:, sent:, code: })
    end
end
