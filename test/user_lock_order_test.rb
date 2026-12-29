# frozen_string_literal: true

require "delegate"

require "passkey_answers"
require "route_states"

# In each transaction of sesam's routes, the user's row is taken (locked
# or written) before a row of theirs is written, or a value spent: two
# requests taking them in opposite orders would each wait for the other
# on a database locking by row. The suite's stores serialize every
# write, so what is asserted is the order of the calls a store is given
# (the core's own: test/user_locked_first_test.rb).
class UserLockOrderTest < Minitest::Test
    include RouteStates
    include PasskeyAnswers

    # A store that writes down the calls of each transaction taking or
    # writing a row, a list each; one made outside any is a list of one.
    class Spy < SimpleDelegator
        attr_reader :transactions

        def initialize(store)
            super
            @transactions = []
        end

        %i[locked insert claim update delete delete_before].each do |call|
            define_method(call) do |table, *args, **equal|
                @transactions << [] unless in_transaction?
                @transactions.last << [call, table]
                super(table, *args, **equal)
            end
        end

        def transaction(&)
            @transactions << [] unless in_transaction?
            super
        end
    end

    # The rows a user's name is in, but their own.
    OWNED = Sesam::Users::OWNED

    # What RouteStates::ROUTES has not: a passkey as each proof it is,
    # an app's code confirming what the application asks, and a one-shot
    # link.
    MORE = [
        [:keyed_in, "/session", -> { { credential: answered } }],
        [:waiting, "/session/second",
         -> { { pending: @pending, credential: second_answer } }],
        [:recovering, "/session/invite",
         -> { { token: @link, password: NEW, key: invitation_answer } }],
        [:confirming_by_app, "/confirm", -> { { totp: code } }],
        [:keyed_in, "/confirm", -> { { credential: confirm_answer } }],
        [:known, "/session/link", -> { { token: link } }]
    ].map { |past, path, body| [:caller, past, :post, path, body] }.freeze

    { routes: ROUTES, more: MORE }.each do |list, routes|
        routes.each do |_whom, past, verb, path, body = nil|
            said = path.is_a?(Proc) ? "/passkeys/:id" : path
            name = "test_#{list}_#{verb}_#{said.tr("/:", "_")}_#{past}"
            raise "#{name} is there twice" if method_defined?(name)
            define_method(name) { assert_ordered(past, verb, path, body) }
        end
    end

    # A wrong answer to a sign-in spends its challenge, and names nobody.
    def test_a_refused_passkey_sign_in_spends_its_challenge_once
        spied(:keyed_in)
        credential = answered(owner: "bruno")
        kept = rack_mock_session.cookie_jar.for(URI("#{ORIGIN}/"))
        assert_refusal 403, "passkey_refused",
                       call(:post, "/session", { credential: })
        clear_cookies
        assert_refusal 422, "ceremony_closed",
                       call(:post, "/session", { credential: },
                            "HTTP_COOKIE" => kept)
    end

    private

    def assert_ordered(past, verb, path, body)
        spied(past)
        asked = path.is_a?(Proc) ? instance_exec(&path) : path
        given = body && instance_exec(&body)
        @store.transactions.clear
        assert_includes 200..299, call(verb, asked, given), last_response.body
        assert_empty @store.transactions.select { late?(it) },
                     "a user's rows written before the user's was taken"
    end

    # The store spied on, alice as `past` leaves her.
    def spied(past)
        @store = Spy.new(@store)
        clear_cookies
        send(past)
    end

    # alice's app asked to confirm, not her password.
    def confirming_by_app
        holding_app
        hooks.define_method(:confirm_by) { |*| %w[totp] }
    end

    # Whether the calls of one transaction write a row before the user's
    # is taken, where they take it at all or write one naming a user
    # anew.
    def late?(calls)
        writes = calls.index { |_call, table| table != :users }
        taken = calls.index { |_call, table| table == :users }
        return false unless writes
        return writes < taken if taken
        calls.any? { |call, table| call == :insert && OWNED.include?(table) }
    end

    # The answers of alice's passkey to the challenge each role has.
    def second_answer
        answer_to("/session/second/challenge", { pending: @pending })
    end

    def invitation_answer
        answer_to("/session/invite/key/challenge", { token: @link })
    end

    def confirm_answer = answer_to("/session/confirm/challenge", {})

    def link
        settings(**@given).tokens.issue("link", "alice", store: @store,
                                                         data: "root")
    end

    def answer_to(path, body)
        call(:post, path, body)
        @client.get(challenge: reply.dig("data", "challenge"),
                    user_verified: true,
                    user_handle: PasskeyAnswers.handle("alice"))
    end
end
