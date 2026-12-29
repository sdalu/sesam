# frozen_string_literal: true

require "openssl"
require "securerandom"
require "uri"

require "sesam/opaque"
require "sesam/seal"

module Sesam
    # Time-based one-time codes (RFC 6238) as an authenticator app makes
    # them: HMAC-SHA1 over the 30-second step, 6 digits, the secret
    # shared once as base32 (RFC 4648) in an otpauth URI. On OpenSSL
    # alone, no gem.
    #
    # The shared secret is a secret at rest: sealed (AES-256-GCM) under
    # a key derived from the one this Totp is given, which the
    # application keeps as it keeps a Session's, with the user's name
    # as associated data, so a row moved to another user opens for no
    # one. The key given is TOTP's own: rotating a Session's secret
    # leaves every enrolment as it was. Rotating TOTP's is giving
    # [current, *previous]: a sealed secret names the key it is under
    # (Seal), opens under whichever that is, and is resealed under the
    # current one at its next code accepted (#resealed).
    class Totp
        include Opaque

        BASE32 = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"

        # A shared secret's length, in bytes (160 bits, RFC 4226's
        # recommendation for SHA-1).
        BYTES = 20

        # Steps either side of now accepted: a phone's clock a little
        # off, a code typed as it turns.
        DRIFT = 1

        attr_reader :issuer, :period, :digits

        # secret: a String of 32 bytes or more, or [current, *previous]
        # of them (Signed.secrets; ArgumentError else), kept as a
        # Session's is; issuer: the name the app shows the code under, a
        # frozen copy (the caller's String changed after changes nothing
        # here).
        def initialize(secret, issuer:, period: 30, digits: 6)
            @seal = Seal.new(secret, "sesam totp seal")
            @issuer = -issuer.to_s
            @period, @digits = shaped(Integer(period), Integer(digits))
            freeze
        end

        # A new shared secret, base32.
        def generate = Totp.base32(SecureRandom.bytes(BYTES))

        # The otpauth URI an authenticator app reads (as a QR code the
        # page draws): the secret shown once, at enrolment.
        def uri(name, base32)
            label = [@issuer, name].map { escaped(it) }.join(":")
            query = { secret: base32, issuer: @issuer, algorithm: "SHA1",
                      digits: @digits, period: @period }
                    .map { |key, value| "#{key}=#{escaped(value)}" }.join("&")
            "otpauth://totp/#{label}?#{query}"
        end

        # `base32` sealed for `name`'s row, under the current key
        # (Seal#seal).
        def seal(name, base32) = @seal.seal(name, base32)

        # The base32 secret `kept` holds for `name`, or nil: tampered
        # with, cut short, sealed under no key of these, or another
        # user's.
        def unseal(name, kept) = @seal.unseal(name, kept)

        # `kept` sealed again for `name` under the current key, or nil:
        # sealed under it already, or not opening (#unseal).
        def resealed(name, kept) = @seal.resealed(name, kept)

        # The code for `base32` at step `step` (RFC 4226's HOTP).
        def code(base32, step)
            digest = OpenSSL::HMAC.digest("SHA1", Totp.unbase32(base32),
                                          [step].pack("Q>"))
            offset = digest.getbyte(-1) & 0x0f
            value = digest[offset, 4].unpack1("N") & 0x7fffffff
            (value % (10**@digits)).to_s.rjust(@digits, "0")
        end

        def step(now = Time.now) = now.to_i / @period

        # The step `code` was made for, now or DRIFT either side, or nil:
        # compared in constant time, each step tried.
        def step_of(base32, code, now: Time.now)
            given = code.to_s
            return nil unless given.ascii_only? &&
                              given.match?(/\A\d{#{@digits}}\z/)
            current = step(now)
            ((current - DRIFT)..(current + DRIFT)).reverse_each.find do |at|
                OpenSSL.fixed_length_secure_compare(code(base32, at), given)
            end
        end

        def self.base32(bytes)
            bytes.unpack1("B*").scan(/.{1,5}/).map do |bits|
                BASE32[bits.ljust(5, "0").to_i(2)]
            end.join
        end

        def self.unbase32(text)
            bits = text.to_s.upcase.delete("=").chars.map do |char|
                index = BASE32.index(char) or
                    raise ArgumentError, "not base32: #{char.inspect}"
                index.to_s(2).rjust(5, "0")
            end.join
            [bits[0, bits.length / 8 * 8]].pack("B*")
        end

        private

        # `part` percent-encoded for a URI, a space as %20 (a form's + is
        # read as a plus by an app that decodes no form).
        def escaped(part)
            URI.encode_www_form_component(part.to_s).gsub("+", "%20")
        end

        # A period no step follows, or digits an app would not show,
        # refused at once rather than at a request.
        def shaped(period, digits)
            raise ArgumentError, "period: seconds, more than 0" unless
                period.positive?
            raise ArgumentError, "digits: 6 to 8" unless (6..8).cover?(digits)
            [period, digits]
        end
    end
end
