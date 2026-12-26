# frozen_string_literal: true

require "base64"
require "openssl"
require "securerandom"

require "sesam/message"

module Sesam
    # A password as it is kept: scrypt from OpenSSL (no gem), its cost
    # and salt written beside the hash so that a later cost still
    # checks an older one. Never kept, logged or shown in clear.
    module Password
        # 2^14 rounds of 8 blocks: 16 MiB and some tens of
        # milliseconds a check, on a small ARM board too.
        COST = { N: 2**14, r: 8, p: 1 }.freeze
        LENGTH = 32
        # The least length a password may have.
        SHORTEST = 12
        # A cost parameter as #digest writes it.
        DECIMAL = /\A[1-9]\d*\z/

        module_function

        # The hash to keep: scrypt$N$r$p$SALT$HASH.
        def digest(password, cost: COST)
            salt = SecureRandom.bytes(16)
            hash = derive(password, salt, cost)
            ["scrypt", cost[:N], cost[:r], cost[:p], encode(salt),
             encode(hash)].join("$")
        end

        # Whether `password` is the one `kept` was made from; false for
        # nothing kept, and for anything not exactly what #digest writes
        # (its six fields, the cost in plain decimal) or that the KDF
        # refuses. Compared in constant time.
        def match?(password, kept)
            found = parsed(kept) or return false
            salt, hash, cost = found
            OpenSSL.secure_compare(
                encode(derive(password, decode(salt), cost)), hash
            )
        rescue ArgumentError, OpenSSL::KDF::KDFError
            false
        end

        # The salt, the hash and the cost `kept` holds, or nil.
        def parsed(kept)
            kind, *cost, salt, hash = kept.to_s.split("$", -1)
            return nil unless kind == "scrypt" && cost.size == 3 &&
                              cost.all?(DECIMAL)
            [salt, hash, %i[N r p].zip(cost.map(&:to_i)).to_h]
        end

        # What is wrong with `password` as a new one (a Message), or nil.
        # Its length is counted in code points.
        def refusal(password)
            text = password.to_s
            if text.length < SHORTEST
                return Message.new(code: :password_too_short,
                                   values: { shortest: SHORTEST })
            end
            return nil unless text.match?(/[[:cntrl:]]/)
            Message.new(code: :password_control_characters)
        end

        def derive(password, salt, cost)
            OpenSSL::KDF.scrypt(password.to_s, salt:, length: LENGTH,
                                               **cost)
        end

        def encode(bytes) = Base64.strict_encode64(bytes)
        def decode(text) = Base64.strict_decode64(text)
    end
end
