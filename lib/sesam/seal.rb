# frozen_string_literal: true

require "base64"
require "openssl"

require "sesam/opaque"
require "sesam/signed"

module Sesam
    # A secret at rest sealed (AES-256-GCM) under keys derived from the
    # secrets given, current first (Signed.secrets), with associated
    # data (whose row it is), so that a value moved to another row opens
    # for no one. A sealed value names its key (KEY_ID), so that it
    # opens under whichever of the keys it is, and is sealed again under
    # the current one when the holder asks (#resealed): a secret rotates
    # without anything sealed lost. What Totp keeps its shared secrets
    # in.
    class Seal
        include Opaque

        # A sealed value: its format's version, then its key's id, the
        # nonce, the ciphertext and the tag, base64url, dot-separated.
        SEALED = "v2"

        # A value sealed before keys had ids: the nonce, the ciphertext
        # and the tag. Opened by trying each key, and resealed as SEALED
        # as any under a previous key.
        UNNAMED = "v1"

        # What a key's id is derived with: the first ID_BYTES of the
        # HMAC under the secret.
        KEY_ID = "sesam key id"
        ID_BYTES = 8

        # GCM's nonce and tag, in bytes: a shorter tag would be guessed
        # in a few tries, so nothing else opens.
        NONCE = 12
        TAG = 16

        # secret: as Signed.secrets takes it; purpose: what the sealing
        # keys are derived with, so that no other key is the same.
        def initialize(secret, purpose)
            @keys = Signed.secrets(secret).map { keyed(it, purpose) }.freeze
            freeze
        end

        # `text` sealed with `data` as associated data, under the
        # current key.
        def seal(data, text)
            id, key = @keys.first
            cipher = OpenSSL::Cipher.new("aes-256-gcm").encrypt
            cipher.key = key
            nonce = cipher.random_iv
            cipher.auth_data = data.to_s
            sealed = cipher.update(text.to_s) + cipher.final
            [SEALED, id, *[nonce, sealed, cipher.auth_tag].map { encode(it) }]
                .join(".")
        end

        # The text `kept` holds for `data`, or nil: tampered with, cut
        # short, sealed under no key of these, or for other data.
        def unseal(data, kept) = opening(data, kept)&.first

        # `kept` sealed again for `data` under the current key, or nil:
        # sealed under it already, or not opening (#unseal).
        def resealed(data, kept)
            text, key = opening(data, kept)
            seal(data, text) if text && key != @keys.first
        end

        private

        # [id, sealing key] for `secret`.
        def keyed(secret, purpose)
            id = OpenSSL::HMAC.digest("SHA256", secret, KEY_ID)[0, ID_BYTES]
            [encode(id), OpenSSL::HMAC.digest("SHA256", secret, purpose)]
                .freeze
        end

        # [text, the key it opened under] for `kept`, or nil.
        def opening(data, kept)
            version, *parts = kept.to_s.b.split(".")
            candidates = keys_for(version, parts) or return nil
            cut = decoded(parts) or return nil
            candidates.each do |key|
                text = opened(key[1], data, cut)
                return [text, key] if text
            end
            nil
        end

        # [nonce, ciphertext, tag] as bytes, or nil: not base64url, or
        # a nonce or a tag cut short.
        def decoded(parts)
            nonce, sealed, tag = parts.map { decode(it) }
            [nonce, sealed, tag] if nonce.bytesize == NONCE &&
                                    tag.bytesize == TAG
        rescue ArgumentError
            nil
        end

        # The keys a value of `version` may be under (its named one for
        # SEALED, taking the id off `parts`, every one for UNNAMED); nil
        # for none, or parts of the wrong count.
        def keys_for(version, parts)
            if version == SEALED && parts.size == 4
                id = parts.shift
                @keys.select { it[0] == id }
            elsif version == UNNAMED && parts.size == 3
                @keys
            end
        end

        def opened(key, data, (nonce, sealed, tag))
            cipher = OpenSSL::Cipher.new("aes-256-gcm").decrypt
            cipher.key = key
            cipher.iv = nonce
            cipher.auth_tag = tag
            cipher.auth_data = data.to_s
            cipher.update(sealed) + cipher.final
        rescue OpenSSL::Cipher::CipherError
            nil
        end

        def encode(bytes) = Base64.urlsafe_encode64(bytes, padding: false)

        def decode(text) = Base64.urlsafe_decode64(text)
    end
end
