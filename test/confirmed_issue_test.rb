# frozen_string_literal: true

require "delegate"

require "totp_held"

# A token a route issues right after a confirmation (the register
# ceremony of POST /passkeys/challenge, the pending enrolment of POST
# /totp/secret) carries the generations that confirmation held, the
# caller's as checked in its spend transaction, never ones read again
# at issuance: a reset between the two gives a token no later read
# accepts.
class ConfirmedIssueTest < Minitest::Test
    include TotpHeld

    # The tokens, running `race` (once) before a token is issued.
    class Racing < SimpleDelegator
        attr_accessor :race

        def issue(...)
            ran = race
            self.race = nil
            ran&.call
            super
        end
    end

    def setup
        super
        @tokens = Racing.new(Sesam::Session.new(SECRET, lifetime: 3600).tokens)
        users.password!("alice", PASSWORD)
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
        call(:post, "/session/second", { pending: reply.dig("data", "pending"),
                                         totp: code })
    end

    # A session whose tokens are the racing ones.
    class RacingSession < Sesam::Session
        def initialize(racing, ...)
            @racing = racing
            super(...)
        end

        def tokens = @racing
    end

    def session = RacingSession.new(@tokens, SECRET, lifetime: 3600)

    def test_a_ceremony_issued_across_a_reset_registers_nothing
        reset_before_issue
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = created(WebAuthn::FakeClient.new(ORIGIN))
        refute_equal 201, call(:post, "/passkeys", { credential: made }),
                     "a ceremony issued across a reset registered a passkey"
    end

    def test_an_enrolment_issued_across_a_reset_enrols_nothing
        Sesam::Totps.new(@store).remove("alice")
        reset_before_issue
        call(:post, "/totp/secret", { current: PASSWORD })
        secret, pending = reply["data"].values_at("secret", "pending")
        first = TOTP.code(secret, TOTP.step)
        refute_equal 201, call(:post, "/totp", { pending:, totp: first }),
                     "an enrolment issued across a reset enrolled an app"
    end

    # The application's own token, issued for its caller after
    # sesam.confirm!, is bound alike: an administrator ending alice's
    # sessions between the two leaves a token that opens nothing.
    def test_an_app_token_issued_across_a_reset_opens_nothing
        link_route
        @tokens.race = -> { users.end_sessions!("alice") }
        assert_equal 200, call(:post, "/me/link", { current: PASSWORD })
        token = reply.dig("data", "token")
        assert_nil @tokens.read("app.mail", token, store: @store),
                   "a token issued across a reset was taken"
    end

    private

    # POST /me/link: alice's token of the application's, issued once
    # its caller is confirmed.
    def link_route
        app.post("/me/link") do
            api = sesam
            api.confirm!(api.body)
            api.answer({ token: api.token("mail", "alice") })
        end
    end

    # An administrator's reset of alice's password, run as the next
    # token is issued: after the confirmation's spend.
    def reset_before_issue
        @tokens.race = -> { users.password!("alice", "reset by the admin") }
    end
end
