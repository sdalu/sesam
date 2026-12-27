# frozen_string_literal: true

require "test_helper"

# A sealed TOTP secret opens only with a full GCM nonce and tag: a tag
# cut short would be guessed in a few tries.
class TotpSealShapeTest < Minitest::Test
    def totp = Sesam::Totp.new("k" * 32, issuer: "app")

    def encode(bytes) = Base64.urlsafe_encode64(bytes, padding: false)

    def test_a_tag_cut_to_one_byte_opens_for_no_value
        version, id, nonce, text, = totp.seal("alice", totp.generate)
                                        .split(".")
        opened = (0..255).filter_map do |byte|
            totp.unseal("alice",
                        [version, id, nonce, text, encode(byte.chr)].join("."))
        end
        assert_empty opened, "a one-byte tag opened a secret"
    end

    def test_a_short_nonce_opens_nothing
        version, id, _, text, tag = totp.seal("alice", totp.generate)
                                        .split(".")
        assert_nil totp.unseal("alice", [version, id, encode("n" * 8), text,
                                         tag].join("."))
    end
end
