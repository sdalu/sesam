# frozen_string_literal: true

require "openssl"

# A passkey's answer to a sign-in's challenge, as a browser gets it: its
# user verified, and the user handle its registration gave, which a
# passkey signing in alone must both return.
module PasskeyAnswers
    # The handle sesam gave `name` (Passkey's default prefix), as the
    # authenticator returns it.
    def self.handle(name) = OpenSSL::Digest.digest("SHA256", "sesam/#{name}")

    def answered(client = @client, owner: "alice")
        call(:post, "/session/challenge")
        client.get(challenge: reply.dig("data", "challenge"),
                   user_verified: true,
                   user_handle: PasskeyAnswers.handle(owner))
    end
end
