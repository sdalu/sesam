# frozen_string_literal: true

require "web_support"

# alice holding an authenticator app (its secret, @secret), offered as
# a proof, with recovery on; a code of hers now, and one of no step
# near now.
module TotpHeld
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def setup
        super
        @given = { recovery: true, second: %w[totp], totp: TOTP }
        @secret = TOTP.generate
        Sesam::Totps.new(@store).enrol("alice", TOTP.seal("alice", @secret))
    end

    def code(ahead = 0) = TOTP.code(@secret, TOTP.step + ahead)

    def wrong
        taken = code
        (1..10).map { (taken.to_i + it).to_s.rjust(6, "0")[-6..] }
               .find { TOTP.step_of(@secret, it).nil? }
    end
end
