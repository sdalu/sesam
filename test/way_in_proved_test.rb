# frozen_string_literal: true

require "totp_held"

# changed is told the proofs that confirmed a change of a way in
# (Change#proofs), the two-call ones too: a passkey registered and an
# app enrolled were confirmed at their first call, and the ceremony's
# or the pending enrolment's token carries that confirmation to the
# second, whose Change records it; an invitation's second proof (an
# app's code) is recorded with the invitation's spend. An audit row
# then says how each way in was proved, not only that it was.
class WayInProvedTest < Minitest::Test
    include TotpHeld

    def app
        @app ||= super.tap do |built|
            seen = @seen = []
            built.test_hooks.define_method(:changed) do |_ctx, change, _|
                seen << change
            end
        end
    end

    def test_a_passkey_added_is_told_its_confirmation
        signed_in_with_no_app
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        made = created(WebAuthn::FakeClient.new(ORIGIN))
        assert_equal 201, call(:post, "/passkeys", { credential: made })
        assert_equal [%w[password], :passkey_added], told_last,
                     "the passkey's confirmation is not told"
    end

    def test_an_app_added_is_told_its_confirmation
        signed_in_with_no_app
        call(:post, "/totp/secret", { current: PASSWORD })
        secret, pending = reply["data"].values_at("secret", "pending")
        step_code = TOTP.code(secret, TOTP.step)
        assert_equal 201, call(:post, "/totp", { pending:, totp: step_code })
        assert_equal [%w[password], :totp_added], told_last,
                     "the app's confirmation is not told"
    end

    def test_an_invitation_s_code_is_told
        token = users.invite("alice", recovery: true)
        assert_equal 200, call(:post, "/session/invite",
                               { token:, password: "z" * 12, totp: code })
        assert_equal %w[totp], @seen.last.proofs.map(&:kind),
                     "the invitation's code is not told"
    end

    private

    # alice signed in by her password alone, her app removed: a second
    # step would leave her signed out.
    def signed_in_with_no_app
        Sesam::Totps.new(@store).remove("alice")
        signed_in_as_alice
    end

    def told_last = [@seen.last.proofs.map(&:kind), @seen.last.kind]
end
