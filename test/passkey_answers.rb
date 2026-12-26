# frozen_string_literal: true

# A passkey's answer to a sign-in's challenge, as a browser gets it: its
# user verified, which a passkey signing in alone must be.
module PasskeyAnswers
    def answered(client = @client)
        call(:post, "/session/challenge")
        client.get(challenge: reply.dig("data", "challenge"),
                   user_verified: true)
    end
end
