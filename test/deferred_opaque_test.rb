# frozen_string_literal: true

require "pp"

require "test_helper"
require "sesam/web"

# A proof deferred whole to its spend (Proof::Deferred) holds the body
# a caller submitted, a password, a code or a token in it: neither it
# nor the confirmation's value holding it (Web::ConfirmSpend::Checked)
# shows any field of the body, however it is printed, while the prover
# still receives the body as given.
class DeferredOpaqueTest < Minitest::Test
    MARKERS = %w[PASSWORD-MARKER-7f3a CODE-MARKER-91c2 TOKEN-MARKER-d04e].freeze

    # A proof whose holds? keeps the body it was handed.
    class Kept < Sesam::Proof
        KIND = "kept"

        attr_reader :given

        def holds?(_user, body, _role, _context)
            @given = body
            proved
        end
    end

    def setup
        @body = { "current" => MARKERS[0], "code" => MARKERS[1],
                  "pending" => MARKERS[2] }
        @proof = Kept.new
        @deferred = @proof.checked("alice", @body, :confirm, nil)
    end

    def test_no_representation_of_the_deferred_shows_the_body
        assert_empty shown(@deferred), "a body's field shown"
    end

    def test_no_representation_of_the_checked_confirmation_shows_the_body
        held = Sesam::Web::ConfirmSpend::Checked.new(proof: @proof, bound: nil,
                                                     checked: @deferred)
        assert_empty shown(held), "a body's field shown by its wrapper"
    end

    def test_the_prover_receives_the_body_as_given
        @proof.spent!(@deferred, nil, nil)
        assert_same @body, @proof.given, "the prover was handed another body"
    end

    # Each representation of `value`, with the markers it shows.
    def shown(value)
        { inspect: value.inspect, to_s: value.to_s,
          pretty_inspect: value.pretty_inspect }
            .transform_values { |text| MARKERS.select { text.include?(it) } }
            .reject { |_how, found| found.empty? }
    end
end
