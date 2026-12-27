# frozen_string_literal: true

module Sesam
    # Included by what holds key material (Session, Tokens, Totp): its
    # inspect names the class and nothing it holds, so that no log, no
    # error page and no console echo shows a key.
    module Opaque
        def inspect = "#<#{self.class}>"
    end
end
