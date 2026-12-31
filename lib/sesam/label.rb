# frozen_string_literal: true

module Sesam
    # What a label given in a browser may be, a passkey's or a key's:
    # short, and text, shown to its owner alone.
    module Label
        # The graphemes a label keeps, and the code points they may
        # make up (a grapheme may be many): what a varchar(255) holds.
        LABEL = 60
        LABEL_CODES = 255
        # A grapheme that shows nothing.
        BLANK = /\A[\p{Space}\p{Cf}]+\z/

        # The label kept of `given`; nil for none, which the page names
        # in its own language. Spaces and invisible marks at either end
        # go (a zero-width space alone is no label); those inside stay,
        # a joiner being part of an emoji. Cut at LABEL graphemes and
        # LABEL_CODES code points, never inside a grapheme, a blank the
        # cut leaves last gone too.
        def self.of(given)
            kept = 0
            label = trimmed(given).first(LABEL).take_while do |grapheme|
                (kept += grapheme.length) <= LABEL_CODES
            end
            ended(label)
            label.empty? ? nil : label.join
        end

        # `given` as text: in UTF-8, control characters and what is no
        # text (bytes not valid in its encoding) taken out, which some
        # stores keep and others refuse.
        def self.text(given)
            given.to_s.encode("UTF-8", invalid: :replace,
                                       undef: :replace, replace: "")
                 .gsub(/[[:cntrl:]]/, "")
        end

        # `given`'s graphemes, as text (.text), those that are
        # blank (spaces, invisible marks alone) gone at either end:
        # judged by grapheme, so the tags that make a flag, invisible on
        # their own, stay with it.
        def self.trimmed(given)
            graphemes = text(given).each_grapheme_cluster.to_a
            graphemes.shift while graphemes.first&.match?(BLANK)
            ended(graphemes)
        end

        # `graphemes`, those blank at its end taken off.
        def self.ended(graphemes)
            graphemes.pop while graphemes.last&.match?(BLANK)
            graphemes
        end
    end
end
