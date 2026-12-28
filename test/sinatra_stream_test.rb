# frozen_string_literal: true

require "web_support"

# A streamed body runs once the dispatch ended: it still reads what
# the Api read (the caller, the body), and writes nothing of a request
# already answered (Api::READS, Request#live!).
class SinatraStreamTest < Minitest::Test
    include WebSupport

    def test_a_stream_reads_the_caller
        app.get("/streamed") { stream { |out| out << "who=#{sesam.who}" } }
        signed_in_as_alice
        call(:get, "/streamed")
        assert_equal [200, "who=alice"],
                     [last_response.status, last_response.body]
    end

    def test_a_stream_signing_in_is_an_answer_error
        app.get("/streamed") do
            api = sesam
            stream { |out| out << api.sign_in("bob", how: "as", by: api.who) }
        end
        signed_in_as_alice
        assert_raises(Sesam::Web::AnswerError) { call(:get, "/streamed") }
    end
end
