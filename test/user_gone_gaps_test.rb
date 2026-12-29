# frozen_string_literal: true

require "delegate"

require "route_states"

# A user removed between any two store calls of a route of sesam's:
# whatever the route was about to refuse, its caller is answered the
# gate's 401, an invitation's holder 404 invitation_closed, a sign-in
# waiting for its second proof 404 pending_closed, a first proof as a
# wrong credential. Each route is asked once for each gap, alice removed
# in it; one gone past the last read that could tell is answered as the
# route found her. A gap inside a transaction is none: the stores run
# them in turn.
class UserGoneGapsTest < Minitest::Test
    include RouteStates

    # A store that runs `race`, once, after its `nth` call from now,
    # `gap` then saying whether that was outside a transaction.
    class Counting < SimpleDelegator
        attr_accessor :race, :nth, :gap

        %i[first all locked delete count insert update claim].each do |name|
            define_method(name) do |*given, **equal|
                super(*given, **equal).tap { called }
            end
        end

        # A transaction's end is one more: past it, a gap.
        def transaction(&)
            super.tap { called unless in_transaction? }
        end

        private

        def called
            return unless race
            self.nth -= 1
            return if nth.positive?
            ran = race
            self.race = nil
            self.gap = !in_transaction?
            ran.call if gap
        end
    end

    GONE = { caller: [401, "sign_in_required"],
             invitation: [404, "invitation_closed"],
             pending: [404, "pending_closed"],
             password: [403, "sign_in_refused"] }.freeze

    ROUTES.each do |whom, past, verb, path, body = nil|
        said = path.is_a?(Proc) ? "/passkeys/:id" : path
        define_method("test_#{verb}_#{said.tr("/:", "_")}") do
            gone_in_each_gap(GONE.fetch(whom), past) do
                asked = path.is_a?(Proc) ? instance_exec(&path) : path
                call(verb, asked, body && instance_exec(&body))
            end
        end
    end

    # So is a wrong second proof, but past the refusal's own read of its
    # user, the last.
    def test_a_wrong_second_proof
        *before, last = answers_in_each_gap(:waiting) do
            call(:post, "/session/second", { pending: @pending, totp: wrong })
        end
        assert_equal [GONE[:pending]], before.uniq
        assert_equal [403, "second_refused"], last
    end

    private

    # The block's answers in each gap (#answers_in_each_gap): `gone`, or
    # the route done.
    def gone_in_each_gap(gone, past, &)
        answers = answers_in_each_gap(past, &)
        refute_empty answers, "no gap was tried"
        assert_empty answers.reject { it.first.between?(200, 299) } - [gone]
    end

    # The block, a call, made once for each of its store calls past
    # `past`, alice removed right after that one where it is outside a
    # transaction: what it answered then, in order.
    def answers_in_each_gap(past, &)
        answers = []
        (1..).each do |nth|
            got = gone_after(nth, past, &)
            return answers if @store.race
            answers << got if @store.gap
        end
    end

    # The block's answer, its status and code, past `past` from a store
    # and a throttle anew, alice removed after its `nth` store call.
    def gone_after(nth, past)
        setup
        real = @store
        @store = Counting.new(real)
        clear_cookies
        send(past)
        @store.nth = nth
        @store.race = -> { Sesam::Users.new(real).remove("alice") }
        [yield, reply["code"]]
    end
end
