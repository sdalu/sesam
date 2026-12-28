# frozen_string_literal: true

require "test_helper"
require "sesam/web"

# Each proof kind owns its web side (Proof#prover): the routes asking
# it, its check and spend, its token purposes and the refusal of a
# route not offered all come from the registry, so that the
# confirmation, the second step, the hooks' defaults and an
# invitation's resets name no kind.
class ProofRegistryTest < Minitest::Test
    WEB = File.expand_path("../lib/sesam/web", __dir__)

    # What reads the registry rather than naming kinds.
    READERS = %w[confirm.rb second_routes.rb code_routes.rb
                 passkey_proof.rb replies.rb invite_routes.rb].freeze

    KINDS = Sesam::Proofs::ALL.map(&:kind)
    CLASSES = Sesam::Proofs::ALL.map { it.name.split("::").last }

    # A kind named: its word quoted, its class, a symbol of its.
    NAMED = /"(?:#{KINDS.join("|")})\b|
             Proofs::(?:#{CLASSES.join("|")})\b|
             :(?:#{KINDS.join("|")})_[a-z_]+/x

    # What still names one, and why: a code's own refusal where the
    # application sent none, and a passkey's where the caller has none
    # to confirm with (each its prover's route), and the change an
    # invitation spent on a password is (the change's kind, a way in
    # set).
    STILL = { "code_routes.rb" => [":code_not_sent"],
              "passkey_proof.rb" => [":passkey_none"],
              "invite_routes.rb" => [":password_set"] }.freeze

    def code_of(file)
        File.readlines(File.join(WEB, file))
            .grep_v(/\A\s*#/).join
    end

    def test_what_reads_the_registry_names_no_kind
        named = READERS.to_h { [it, code_of(it).scan(NAMED)] }
                       .reject { |_, found| found.empty? }
        assert_equal STILL, named, "a kind named outside the registry"
    end

    # Each kind a body carries is proved by a route set of the web's;
    # a fresh sign-in, by the session alone, has none.
    def test_each_kind_names_its_prover_among_the_route_sets
        provers = Sesam::Proofs::ALL.to_h { [it.kind, it.new.prover] }
        assert_nil provers.delete("fresh"), "a fresh sign-in's prover"
        provers.each do |kind, prover|
            assert_includes Sesam::Web::SETS, Sesam::Web.const_get(prover),
                            "#{kind}'s prover"
        end
    end

    # Each purpose a kind waits on is a token purpose, as it says.
    def test_each_kinds_purposes_are_token_purposes
        Sesam::Proofs.purposes.each do |name, longest, bind|
            purpose = Sesam::Tokens::PURPOSES.fetch(name)
            assert_equal [longest, bind], [purpose.longest, purpose.bind],
                         "#{name}'s purpose"
        end
        assert_equal %w[code.second code.confirm totp].sort,
                     Sesam::Proofs.purposes.map(&:first).sort,
                     "the kinds' purposes"
    end
end
