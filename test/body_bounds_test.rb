# frozen_string_literal: true

require "web_support"

# A body is read at most Body::MAX bytes (413 body_too_large past it,
# whatever its Content-Length says), and every string in it, key or
# value, at any depth, is valid UTF-8 free of NUL (422 body_not_text
# else): what a route hands a regex or the store is text.
class BodyBoundsTest < Minitest::Test
    include WebSupport

    # Body::MAX, as README says it.
    MAX = 64 * 1024

    # An input counting the bytes read of it.
    class Counted < StringIO
        def taken = @taken.to_i

        def read(...)
            super.tap { @taken = taken + it.to_s.bytesize }
        end
    end

    def app
        @app ||= super.tap do |built|
            built.post("/keys") { sesam.answer(sesam.body.keys) }
        end
    end

    def test_the_limit_is_a_constant
        assert_equal MAX, Sesam::Web::Body::MAX
    end

    def test_a_body_of_the_limit_is_read
        assert_equal 200, sized(MAX), "a body of Body::MAX was refused"
        assert_equal ["pad"], reply["data"]
    end

    def test_a_body_past_the_limit_is_refused
        assert_equal 413, sized(MAX + 1), "a body past Body::MAX was read"
        assert_equal "body_too_large", reply["code"]
        assert_equal "body", reply["field"]
    end

    # A length said short is no way past it: the read itself stops.
    def test_a_body_past_the_limit_said_short_is_refused
        text = padded(MAX + 1)
        post("https://#{HOST}/keys", text,
             from(LAN, "CONTENT_TYPE" => "application/json",
                       "CONTENT_LENGTH" => "10"))
        assert_refusal 413, "body_too_large",
                       last_response.status,
                       "the read went past Body::MAX"
    end

    # The rest is left unread: a body of any size takes no more memory.
    def test_the_read_stops_at_the_limit
        input = Counted.new(padded(4 * MAX))
        answer = Rack::MockRequest.new(app).post(
            "https://#{HOST}/keys",
            input:, **from(LAN, "CONTENT_TYPE" => "application/json",
                                "CONTENT_LENGTH" => "10")
        )
        assert_equal 413, answer.status
        assert_operator input.taken, :<=, MAX + 1, "read past Body::MAX"
    end

    def test_a_string_not_utf_8_is_refused
        assert_not_text(%({"name":"\xff"}).b)
    end

    def test_a_nul_in_a_value_is_refused
        assert_not_text(%({"name":"al\\u0000ice"}))
    end

    def test_a_nul_in_a_key_is_refused
        assert_not_text(%({"na\\u0000me":"alice"}))
    end

    def test_a_string_deep_inside_is_checked
        assert_not_text(%({"a":[{"b":["\\u0000"]}]}))
    end

    def test_plain_text_passes
        assert_equal 200, raw(%({"name":"élodie","n":[1,"x"]}))
        assert_equal %w[name n], reply["data"]
    end

    private

    def assert_not_text(text)
        assert_equal 422, raw(text), "a body not text was taken"
        assert_equal "body_not_text", reply["code"]
        assert_equal "body", reply["field"]
    end

    # A JSON object of exactly `size` bytes.
    def padded(size)
        frame = %({"pad":""})
        %({"pad":"#{"x" * (size - frame.bytesize)}"})
    end

    def sized(size) = raw(padded(size))

    def raw(text)
        post("https://#{HOST}/keys", text,
             from(LAN, "CONTENT_TYPE" => "application/json"))
        last_response.status
    end
end
