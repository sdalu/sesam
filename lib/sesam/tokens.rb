# frozen_string_literal: true

require "base64"
require "openssl"
require "securerandom"

require "sesam/signed"
require "sesam/stamp"

module Sesam
    # Single-use tokens, each for one purpose: a one-shot link, an
    # application's confirmation of a new mail address. Signed, not
    # stored, as a ceremony's challenge is, under a key derived from the
    # secret and the purpose, so that no token passes for another
    # purpose's, nor for a session cookie. A token names a user, carries
    # the moment it was made (so that ending the user's sessions can
    # withdraw it) and the data it was given (any text: the address to
    # confirm), and lasts its seconds. Spending it once is the caller's
    # to see to (Spent), and so is checking that its user exists.
    class Tokens
        # A purpose: a word, dots allowed.
        PURPOSE = /\A[a-z][a-z0-9_.-]{0,63}\z/

        # The longest a token lasts, in seconds.
        LONGEST = 86_400

        # Random bytes in each token, so that two made for the same
        # purpose, user, data and millisecond differ: spending one
        # (Spent, keyed by the token) leaves the other.
        NONCE = 12

        # A token read back: whose, made when (milliseconds), with what.
        Token = Data.define(:name, :issued, :data)

        # secret: a String of 32 bytes or more (ArgumentError else).
        def initialize(secret)
            @secret = Signed.secret(secret)
            freeze
        end

        # A token for `purpose` naming `name`, carrying `data`, lasting
        # `seconds` (1 to LONGEST); ArgumentError for a purpose that is
        # no word or seconds out of bounds.
        def issue(purpose, name, seconds:, data: "", now: Time.now)
            unless (1..LONGEST).cover?(seconds)
                raise ArgumentError, "seconds: 1 to #{LONGEST}"
            end
            unless data.to_s.dup.force_encoding("UTF-8").valid_encoding?
                raise ArgumentError, "data: text, UTF-8"
            end
            Signed.stamp(payload(name, data, now), now + seconds,
                         key(purpose))
        end

        # The token for `purpose` (Token), or nil: forged, lapsed or
        # another purpose's alike.
        def redeem(purpose, token, now: Time.now)
            value = Signed.unstamp(token, now, key(purpose)) or return nil
            name, issued, carried, nonce = value.split(":", 4)
            return nil if nonce.nil?
            data = Base64.urlsafe_decode64(carried.to_s).force_encoding("UTF-8")
            Token.new(name:, issued: Integer(issued), data:)
        rescue ArgumentError, TypeError
            nil
        end

        # A keyed digest of `text` for `purpose` (hex), for what a token
        # carries that its holder must not read back (a mailed code):
        # under a key of its own, never a stamp's.
        def digest(purpose, text)
            OpenSSL::HMAC.hexdigest("SHA256", key("#{purpose}.digest"), text)
        end

        private

        # NAME:ISSUED_MS:DATA:NONCE, the data and the nonce base64url.
        def payload(name, data, now)
            carried = Base64.urlsafe_encode64(data.to_s, padding: false)
            nonce = Base64.urlsafe_encode64(SecureRandom.bytes(NONCE),
                                            padding: false)
            "#{name}:#{Stamp.ms(now)}:#{carried}:#{nonce}"
        end

        def key(purpose)
            unless PURPOSE.match?(purpose.to_s)
                raise ArgumentError, "purpose: a word, as #{PURPOSE.inspect}"
            end
            OpenSSL::HMAC.digest("SHA256", @secret, "sesam token #{purpose}")
        end
    end
end
