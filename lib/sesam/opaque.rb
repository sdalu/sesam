# frozen_string_literal: true

module Sesam
    # Included by what holds key material (Session, Tokens, Totp) or a
    # caller's secret (Proof::Deferred, a submitted body): its inspect,
    # to_s and pretty print (pp) name the class and nothing it holds,
    # so that no log, no error page, no console echo and no dump of a
    # value holding it shows a key or a password.
    module Opaque
        def inspect = "#<#{self.class}>"
        def to_s = inspect
        def pretty_print(printer) = printer.text(inspect)
    end
end
