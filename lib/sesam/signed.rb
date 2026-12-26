# frozen_string_literal: true

require "base64"
require "openssl"

module Sesam
    # A value and its expiry signed together with HMAC-SHA256, as
    # base64url("VALUE EXPIRY_S").base64url(MAC): what a session cookie,
    # a ceremony's challenge and a token are. The value holds no space.
    module Signed
        module_function

        def stamp(value, expiry, key)
            payload = Base64.urlsafe_encode64("#{value} #{expiry.to_i}",
                                              padding: false)
            "#{payload}.#{sign(payload, key)}"
        end

        # The value, or nil: forged, tampered with or expired alike.
        def unstamp(offered, now, key)
            payload, mac = offered.to_s.split(".", 2)
            return nil unless payload && mac && signed?(payload, mac, key)
            value, expiry = decode(payload)
            value if value && expiry > now.to_i
        end

        def sign(payload, key)
            Base64.urlsafe_encode64(
                OpenSSL::HMAC.digest("SHA256", key, payload), padding: false
            )
        end

        def signed?(payload, mac, key)
            OpenSSL.secure_compare(sign(payload, key), mac)
        end

        def decode(payload)
            value, expiry = Base64.urlsafe_decode64(payload).split(" ", 2)
            [value, expiry.to_i]
        rescue ArgumentError
            [nil, 0]
        end
    end
end
