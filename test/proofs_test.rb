# frozen_string_literal: true

require "test_helper"
require "suite_policies"

# The proof registry (Sesam::Proofs): every kind of proof sesam knows,
# each saying the roles it plays (first, second, confirm), in one
# order; what a session may say it was given by comes from it, as do
# the kinds an application may ask second (Settings#second).
class ProofsTest < Minitest::Test
    STORE = ->(&block) { block.call(TestStore.fresh) }

    def test_every_kind_is_one_class_of_the_registry
        assert_equal %w[password passkey totp code fresh],
                     Sesam::Proofs::ALL.map(&:kind), "the registry's kinds"
        assert(Sesam::Proofs::ALL.all? { it < Sesam::Proof })
        assert Sesam::Proofs::ALL.frozen?
    end

    def test_each_kind_says_its_roles
        roles = Sesam::Proofs::ALL.to_h { [it.kind, it.roles] }
        assert_equal({ "password" => %i[first confirm],
                       "passkey" => %i[first second confirm],
                       "totp" => %i[second confirm],
                       "code" => %i[second confirm],
                       "fresh" => %i[confirm] }, roles, "a kind's roles")
    end

    # A first proof alone, or followed by a second of another kind.
    def test_the_hows_are_the_firsts_and_their_pairs
        assert_equal %w[password passkey password+passkey password+totp
                        password+code passkey+totp passkey+code],
                     Sesam::Proofs.hows, "the hows a session may say"
        assert Sesam::Proofs.hows.frozen?
    end

    # What Settings#second answers: the kinds asked second, in the
    # order given, each the registry's.
    def test_the_settings_ask_kinds_of_the_registry
        asked = settings(second: %w[code totp],
                         totp: Sesam::Totp.new("t" * 32, issuer: "app"))
                .second
        assert_equal %w[code totp], asked, "the kinds asked second"
        assert asked.frozen?
    end

    # Only a kind playing a second proof may be asked second: a
    # password and a fresh sign-in are no setting.
    def test_only_second_proofs_may_be_asked_second
        %w[password fresh sms].each do |kind|
            assert_raises(Sesam::Settings::Error, kind) do
                settings(second: [kind])
            end
        end
    end

    private

    def settings(**)
        session = Sesam::Session.new("s" * 40, lifetime: 60, marked_for: 60)
        given = { session:, fresh_for: 60, proxies: [],
                  sign_in: %w[password], ** }
        Sesam::Settings.new(store: STORE, **SuitePolicies.laid(given))
    end
end
