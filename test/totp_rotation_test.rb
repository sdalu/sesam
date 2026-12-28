# frozen_string_literal: true

require "web_support"

# An app's secret sealed under the previous TOTP key still checks its
# codes once the key has rotated, and is resealed under the current one
# by the code that succeeds.
class TotpRotationTest < Minitest::Test
    include WebSupport

    OLD = Sesam::Totp.new("o" * 32, issuer: "app")
    NEW = Sesam::Totp.new("n" * 32, issuer: "app")
    SECRET = "JBSWY3DPEHPK3PXPJBSWY3DP"

    def setup
        super
        @given = { second: %w[totp],
                   totp: Sesam::Totp.new(["n" * 32, "o" * 32], issuer: "app") }
    end

    def test_a_code_under_the_previous_key_signs_in_and_reseals
        users.password!("alice", PASSWORD)
        totps = Sesam::Totps.new(@store)
        totps.enrol("alice", OLD.seal("alice", SECRET))
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        pending = reply.dig("data", "pending")
        code = NEW.code(SECRET, NEW.step)
        assert_equal 200, call(:post, "/session/second",
                               { pending:, totp: code })
        assert_equal SECRET, NEW.unseal("alice", totps.of("alice").secret),
                     "the secret was not resealed under the current key"
    end
end
