# frozen_string_literal: true

require "test_helper"

# A Forwarded header read as RFC 7239 writes it: a comma or a semicolon
# inside a quoted-string splits nothing (what it holds is kept as
# written, an address or not), and a hop whose element is malformed
# names no address ("").
class ForwardedQuotedTest < Minitest::Test
    def fors(header) = Sesam::Forwarded.fors(header)

    def test_a_comma_inside_quotes_splits_no_hop
        assert_equal ["198.51.100.1, 203.0.113.9", "192.0.2.61"],
                     fors('for="198.51.100.1, 203.0.113.9", for=192.0.2.61'),
                     "a quoted comma split a hop"
    end

    def test_a_semicolon_inside_quotes_splits_no_pair
        assert_equal ["192.0.2.60"],
                     fors('by="x;for=203.0.113.9";for=192.0.2.60'),
                     "a quoted semicolon made a pair"
    end

    def test_an_escaped_quote_stays_inside
        assert_equal ['a"b, c', "192.0.2.61"],
                     fors('for="a\\"b, c", for=192.0.2.61')
    end

    # An unterminated quote runs to the end: nothing after it is a hop
    # of its own, and its own names no address.
    def test_an_unterminated_quote_names_no_address
        assert_equal ["192.0.2.60", ""],
                     fors('for=192.0.2.60, for="203.0.113.9, for=192.0.2.61'),
                     "an unterminated quote was read past"
    end

    def test_a_malformed_element_names_no_address
        assert_equal ["", "", "", "192.0.2.61"],
                     fors('for, for="192.0.2.7"x, for=1.2.3.4;for=5.6.7.8, ' \
                          "for=192.0.2.61")
    end
end
