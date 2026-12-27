# frozen_string_literal: true

require "web_support"

# sesam_user!: the caller's user name by a credential of their own, a
# key or a session, for an application's rule of who may (an
# administrator's routes). The LAN is refused (403 user_required), a
# caller known at an address by a user's name too, having proved
# nothing; a marked session (someone acting as the user) is refused
# (403 proof_required): an administrator acting as a user is not one.
class SesamUserTest < Minitest::Test
    include WebSupport

    def setup
        super
        app.get("/user") { sesam_answer({ name: sesam_user! }) }
    end

    def test_a_key_names_its_user
        assert_equal 200, user_by("HTTP_AUTHORIZATION" => "Bearer #{ALICE}")
        assert_equal "alice", reply.dig("data", "name")
    end

    def test_a_session_names_its_user
        signed_in_as_alice
        assert_equal 200, user_by
        assert_equal "alice", reply.dig("data", "name")
    end

    def test_the_lan_is_refused
        assert_equal 403, user_by(peer: LAN)
        assert_equal "user_required", reply["code"]
    end

    def test_an_address_known_by_a_user_s_name_is_refused
        users.address!("alice", LAN)
        call(:get, "/secret", peer: LAN)
        assert_equal "alice", reply.dig("data", "who"), "who is not alice"
        assert_equal 403, user_by(peer: LAN)
        assert_equal "user_required", reply["code"]
    end

    def test_a_marked_session_is_refused
        call(:post, "/as/alice", peer: LAN)
        assert_equal 403, user_by
        assert_equal "proof_required", reply["code"]
    end

    private

    def user_by(peer: WAN, **headers) = call(:get, "/user", peer:, **headers)
end
