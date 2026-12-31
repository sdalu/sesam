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

        # The costs sesam writes and reads: N a power of two, from a cost
        # no check should be cheaper than to one no small board can
        # afford (1 GiB at r 8), r and p small; N below 2^(16r) too
        # (#bounded?). A stored cost outside them is no hash of sesam's,
        # and costs no work to refuse.
        BOUNDS = { N: ((2**10)..(2**20)), r: (1..16), p: (1..16) }.freeze

        module_function

        # The hash to keep: scrypt$N$r$p$SALT$HASH.
        def digest(password, cost: COST)
            unless bounded?(cost)
                raise ArgumentError, "cost: N a power of two in " \
                                     "#{BOUNDS[:N]} below 2**(16r), " \
                                     "r and p in 1..16"
            end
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

        # Whether `kept` is a hash weaker than `than`: less work (N*r*p)
        # or less memory (N), which a right password is digested again
        # for. One as strong or stronger is kept as it is: an older
        # COST, or another application's, must never weaken it.
        def weaker?(kept, than: COST)
            cost = parsed(kept)&.last or return false
            cost[:N] < than[:N] || work(cost) < work(than)
        end

        def work(cost) = cost[:N] * cost[:r] * cost[:p]

        # The salt, the hash and the cost `kept` holds, or nil.
        def parsed(kept)
            text = kept.to_s
            return nil unless text.valid_encoding?
            kind, *cost, salt, hash = text.split("$", -1)
            return nil unless kind == "scrypt" && cost.size == 3 &&
                              cost.all?(DECIMAL)
            cost = %i[N r p].zip(cost.map(&:to_i)).to_h
            [salt, hash, cost] if bounded?(cost)
        end

        # Whether `cost` is within BOUNDS, N a power of two and below
        # 2^(16r), the most scrypt is defined for (RFC 7914) and the KDF
        # takes.
        def bounded?(cost)
            n, r = cost.values_at(:N, :r).map(&:to_i)
            BOUNDS.all? { |key, range| range.cover?(cost[key].to_i) } &&
                n.nobits?(n - 1) && n < 2**(16 * r)
        end

        # What is wrong with `password` as a new one (a Message), or nil:
        # bytes not valid in its encoding (UTF-8 from a body) are no
        # text, whose characters nothing could count. Its length is
        # counted in code points.
        def refusal(password)
            text = password.to_s
            return Message.new(code: :password_malformed) unless
                text.valid_encoding?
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
