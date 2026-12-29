# frozen_string_literal: true

require "mailed_code_support"

# A code confirming a caller is refused by what confirm! was given,
# never by the request's body: whichever Hash the application hands it
# (the body itself, a proof nested in it, a form's params), a wrong
# code is 403 and the last guess spends its token in the store.
class CodeGivenHashTest < Minitest::Test
    include MailedCodeSupport

    GUESSES = Sesam::Settings::LIMITS[:code_guesses]
    BY = %w[code].freeze

    # Each route, by what it gives confirm!.
    GIVEN = { "flat" => ->(app) { app.sesam.body },
              "nested" => ->(app) { app.sesam.body["proof"] },
              "form" => :params.to_proc }.freeze

    def setup
        super
        GIVEN.each { |path, given| routed(path, given) }
        signed_in_without_a_second
        @sent.clear
        call(:post, "/session/confirm/code", {})
        @token = reply.dig("data", "sent")
    end

    GIVEN.each_key do |path|
        define_method(:"test_a_wrong_code_given_#{path}_is_refused") do
            assert_refusal 403, "second_refused", confirm(path, wrong)
            assert_equal 200, confirm(path, right), "one wrong code spent it"
        end

        define_method(:"test_the_last_guess_given_#{path}_spends_it") do
            GUESSES.times { confirm(path, wrong) }
            app.test_settings.throttle.clear_prefix!("") # a restart
            assert_refusal 403, "second_refused", confirm(path, right),
                           "a code past its guesses opened again"
        end
    end

    private

    # POST /`path`: its caller confirmed by what `given` takes of it.
    def routed(path, given)
        app.post("/#{path}") do
            sesam.answer({ name: sesam.confirm!(given.call(self), by: BY) })
        end
    end

    def right = @sent.last[1]

    # The guess no code sent was: its first digit moved.
    def wrong = "#{(right[0].to_i + 1) % 10}#{right[1..]}"

    def confirm(path, code)
        proof = { code:, sent: @token }
        return form(proof) if path == "form"
        call(:post, "/#{path}", path == "nested" ? { proof: } : proof)
    end

    def form(proof)
        WebSupport.bind(app)
        post("https://#{HOST}/form", proof,
             from(WAN, "CONTENT_TYPE" => "application/x-www-form-urlencoded"))
        last_response.status
    end
end
