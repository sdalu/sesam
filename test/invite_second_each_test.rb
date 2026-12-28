# frozen_string_literal: true

require "minitest/mock"

require "totp_held"

# What an invitation's spend asks besides its token is read off what
# its user holds (InviteSecond): an app enrolled and kept by the
# issuer's policy (a recovery link's always) asks its code. Every kind
# guarding the spend is asked, each in the same body, not one of
# them, and each proof is recorded on the spend's Change. A passkey
# made to guard, held, stands for a second kind here
# (RecoveryKeyAskedTest has one guarding as Settings#second says).
class InviteSecondEachTest < Minitest::Test
    include TotpHeld

    def app
        @app ||= super.tap do |built|
            seen = @seen = []
            built.test_hooks.define_method(:changed) do |_ctx, change, _|
                seen << change
            end
        end
    end

    def test_a_recovery_link_is_spent_only_with_the_app_s_code
        token = users.invite("alice", recovery: true)
        assert_equal 403, spent(token)
        assert_equal "confirmation_required", reply["code"]
        assert_equal 200, spent(token, totp: code)
    end

    def test_each_kind_guarding_is_asked
        token = users.invite("alice", recovery: true)
        guarded do
            assert_equal 403, spent(token, totp: code)
            assert_equal %w[confirmation_required key],
                         reply.values_at("code", "field")
            assert_equal({ "by" => "passkey" }, reply["values"])
        end
        refute_nil users.invitation(token), "spent on one proof of two"
    end

    def test_each_proof_is_recorded
        token = users.invite("alice", recovery: true)
        guarded do
            assert_equal 200, spent(token, totp: code, key: {})
        end
        assert_equal %w[passkey totp], @seen.last.proofs.map(&:kind)
    end

    private

    def spent(token, **given)
        call(:post, "/session/invite", { token:, password: "z" * 12,
                                         **given })
    end

    # The block run where a passkey guards an invitation, alice holding
    # one, and holds whatever key is given.
    def guarded(&)
        passkey = Sesam::Proofs::Passkey.new
        passkey.define_singleton_method(:guards_invitation?) { |*| true }
        passkey.define_singleton_method(:usable?) { |*| true }
        passkey.define_singleton_method(:holds_invitation?) do |_, body, _|
            proved unless body["key"].nil?
        end
        Sesam::Proofs::Passkey.stub(:new, passkey, &)
    end
end
