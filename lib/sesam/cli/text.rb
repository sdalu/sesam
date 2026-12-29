# frozen_string_literal: true

module Sesam
    class CLI
        # Arguments and input as the UTF-8 a store keeps, whatever the
        # process's locale: under LC_ALL=C they come as ASCII their bytes
        # are not, under a Latin-1 one as its own.
        module Text
            # `given` as UTF-8: its bytes where they are, else read as
            # its encoding says; nil where neither makes a text.
            def self.utf8(given)
                text = given.dup.force_encoding(Encoding::UTF_8)
                return text if text.valid_encoding?
                return if [Encoding::UTF_8, Encoding::US_ASCII,
                           Encoding::BINARY].include?(given.encoding)
                given.encode(Encoding::UTF_8)
            rescue EncodingError
                nil
            end

            # `given`, shown whatever it is: what makes no text as "?".
            def self.shown(given)
                text = given.to_s
                utf8(text) || text.dup.force_encoding(Encoding::UTF_8)
                                  .scrub("?")
            end
        end
    end
end
