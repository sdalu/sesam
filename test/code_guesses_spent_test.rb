# frozen_string_literal: true

require "web_support"

# A mailed code's guesses close for good: the last one it takes spends
# its token in the store (Spent), so that neither the throttle's window
# passing nor a restart forgetting the count opens it again; and a
# throttle whose window is shorter than a code's life is refused where
# codes are offered, since its count would lapse while the code lives.
class CodeGuessesSpentTest < Minitest::Test
    include WebSupport

    GUESSES = Sesam::Settings::LIMITS[:code_guesses]

    def setup
        super
        @given = { second: %w[code] }
        hooked
        users.password!("alice", PASSWORD)
    end

    def test_a_sign_in_s_code_stays_closed_once_the_count_is_forgotten
        pending = first_proof
        sent = code_for(pending)
        GUESSES.times { second(pending, sent, wrong) }
        restarted
        assert_equal 403, second(pending, sent, @sent.last[1]),
                     "a code past its guesses opened again"
        assert_equal "second_refused", reply["code"]
    end

    def test_a_confirmation_s_code_stays_closed_once_the_count_is_forgotten
        app.define_method(:sesam_confirm_by) { |*| %w[code] }
        signed_in_without_a_second
        sent = confirm_code
        GUESSES.times { call(:post, "/confirm", { sent:, code: wrong }) }
        restarted
        assert_equal 403, call(:post, "/confirm",
                               { sent:, code: @sent.last[1] }),
                     "a code past its guesses opened again"
        assert_equal "second_refused", reply["code"]
    end

    # One guess short of the limit leaves the code open.
    def test_a_code_short_of_its_guesses_stays_open
        pending = first_proof
        sent = code_for(pending)
        (GUESSES - 1).times { second(pending, sent, wrong) }
        restarted
        assert_equal 200, second(pending, sent, @sent.last[1])
    end

    def test_a_throttle_shorter_than_a_code_s_life_is_refused
        lives = Sesam::Tokens::PURPOSES.fetch("code.second").longest
        short = Sesam::Throttle.new(window: lives - 1)
        error = assert_raises(Sesam::Settings::Error) do
            settings(second: %w[code], throttle: short)
        end
        assert_match(/\Athrottle: /, error.message)
        assert settings(second: %w[code],
                        throttle: Sesam::Throttle.new(window: lives))
        assert settings(throttle: short), "refused where no code is offered"
    end

    private

    # The guess no code sent was: its first digit moved.
    def wrong
        code = @sent.last[1]
        "#{(code[0].to_i + 1) % 10}#{code[1..]}"
    end

    # What a restart forgets: every count in memory.
    def restarted = app.settings.sesam.throttle.clear_prefix!("")

    def hooked
        @sent = sent = []
        app.define_method(:sesam_send_code) do |name, code, why|
            sent << [name, code, why]
            true
        end
        @asks = asks = [true]
        app.define_method(:sesam_second_by) do |_name, _first, usable|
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

    def confirm_code
        assert_equal 202, call(:post, "/session/confirm/code")
        reply.dig("data", "sent")
    end

    def code_for(pending)
        assert_equal 202, call(:post, "/session/second/code", { pending: })
        reply.dig("data", "sent")
    end

    def second(pending, sent, code)
        call(:post, "/session/second", { pending:, sent:, code: })
    end
end
