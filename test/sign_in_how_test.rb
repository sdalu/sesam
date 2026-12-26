# frozen_string_literal: true

require "web_support"

# How a session was given, as the application reads it, and what a
# session given on a user's behalf may not do.
class SignInHowTest < Minitest::Test
    include WebSupport

    def test_a_caller_says_how_it_came
        assert_equal "lan", whoami(peer: LAN)
        assert_equal "key", whoami("HTTP_AUTHORIZATION" => "Bearer #{ALICE}")
        signed_in_as_alice
        call(:get, "/session")
        assert_equal ["alice", "password", nil],
                     reply["data"].values_at("name", "how", "by")
    end

    # Someone acting as alice (an administrator's route) holds a
    # session marked so, and by whom.
    def test_a_session_given_as_someone_says_by_whom
        assert_equal 200, call(:post, "/as/alice", peer: LAN)
        call(:get, "/session")
        assert_equal ["alice", "as", "lan:#{LAN}"],
                     reply["data"].values_at("name", "how", "by")
        assert_equal 200, call(:get, "/secret")
    end

    # A marked session changes no way in: not the password, not the
    # passkeys.
    def test_a_marked_session_changes_no_way_in
        users.password!("alice", PASSWORD)
        call(:post, "/as/alice", peer: LAN)
        assert_equal 403, call(:put, "/session/password",
                               { current: PASSWORD, password: "z" * 12 })
        assert_equal "proof_required", reply["code"]
        assert_equal 403, call(:post, "/passkeys/challenge")
        assert_equal "proof_required", reply["code"]
        assert users.password_match?("alice", PASSWORD)
    end

    # It may list the passkeys, as its user would see them.
    def test_a_marked_session_lists_the_passkeys
        call(:post, "/as/alice", peer: LAN)
        assert_equal 200, call(:get, "/passkeys")
    end

    # A session proved twice says both, first then second; a pair of
    # the same proof, or an unknown second, is no session.
    def test_a_second_proof_is_said_with_the_first
        held = session.held_from(paired("password+totp"))
        assert_equal %w[password totp], held.proofs
        assert_nil session.held_from(paired("passkey+passkey", raw: true))
    end

    def test_an_unknown_second_and_a_link_say_no_proof
        assert_raises(ArgumentError) do
            session.cookie_for("alice", "/", how: "password+sms",
                                             gens: gens_of("alice"))
        end
        link = session.link_for("alice", by: "root")
        assert_empty session.link_from(link).proofs
    end

    private

    def whoami(peer: WAN, **headers)
        call(:get, "/session", peer:, **headers)
        reply.dig("data", "how")
    end

    def paired(how, raw: false)
        gens = gens_of("alice")
        value = if raw
                    session.send(:stamp, "alice:1:#{gens.sessions}:" \
                                         "#{gens.given}:#{how}:",
                                 Time.now + 60)
                else
                    session.cookie_for("alice", "/", how:, gens:)[:value]
                end
        { "HTTP_COOKIE" => "sesam_session=#{value}" }
    end
end
