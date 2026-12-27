# frozen_string_literal: true

require "base64"
require "openssl"

module Sesam
    # A value and its expiry signed together with HMAC-SHA256, as
    # base64url("VALUE EXPIRY_S").base64url(MAC): what a session cookie
    # and a token (a ceremony's challenge among them) are. The value
    # holds no space.
    module Signed
        module_function

        # The shortest secret a stamp is signed under, in bytes.
        SHORTEST = 32

        # A stamp on the wire: base64url, a dot, base64url. Matched on
        # the bytes, so that what is not even valid text is refused
        # before any split could raise on it.
        WIRE = /\A[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\z/n

        # A frozen binary copy of `secret`, so that the caller's buffer
        # changed later changes nothing; ArgumentError unless it is a
        # String of SHORTEST bytes or more: a short one is guessed
        # offline from a single cookie.
        def secret(secret)
            unless secret.is_a?(String) && secret.bytesize >= SHORTEST
                raise ArgumentError, "secret: a String of #{SHORTEST} " \
                                     "bytes or more"
            end
            secret.b.freeze
        end

        # The secrets `given` is, current first, each as #secret makes
        # it: one String, or an Array [current, *previous], so that a
        # secret rotates without signing anyone out (what is made is
        # under the current one, what is read under any).
        # ArgumentError for an empty Array or a secret #secret refuses.
        def secrets(given)
            list = given.is_a?(Array) ? given : [given]
            raise ArgumentError, "secret: [current, *previous]" if list.empty?
            list.map { secret(it) }.freeze
        end

        def stamp(value, expiry, key)
            payload = Base64.urlsafe_encode64("#{value} #{expiry.to_i}",
                                              padding: false)
            "#{payload}.#{sign(payload, key)}"
        end

        # The value (UTF-8), or nil: forged, tampered with, expired or
        # not text alike.
        def unstamp(offered, now, keys) = opened(offered, now, keys)&.first

        # The value (as #unstamp) and its expiry (a Time), or nil, for
        # an offer not of the WIRE alphabet too; signed under `keys`, one
        # key or a list of them, any of which is taken.
        def opened(offered, now, keys)
            wire = offered.to_s.b
            return nil unless WIRE.match?(wire)
            payload, mac = wire.split(".", 2)
            return nil unless Array(keys).any? { signed?(payload, mac, it) }
            value, expiry = decode(payload)
            [value, Time.at(expiry)] if value && expiry > now.to_i
        end

        def sign(payload, key)
            Base64.urlsafe_encode64(
                OpenSSL::HMAC.digest("SHA256", key, payload), padding: false
            )
        end

        def signed?(payload, mac, key)
            OpenSSL.secure_compare(sign(payload, key), mac)
        end

        # The value as text, UTF-8, and its expiry; [nil, 0] for a
        # payload that is no base64url or whose value is not valid UTF-8,
        # so that no name read back is binary.
        def decode(payload)
            text = Base64.urlsafe_decode64(payload).force_encoding("UTF-8")
            return [nil, 0] unless text.valid_encoding?
            value, expiry = text.split(" ", 2)
            [value, expiry.to_i]
        rescue ArgumentError
            [nil, 0]
        end
    end
end
