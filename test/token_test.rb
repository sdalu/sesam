# frozen_string_literal: true

require "web_support"

# A token of the application's own purpose (a new mail address to
# confirm): spent once, in its own route, and a proof of the last
# minute asked for.
class TokenTest < Minitest::Test
    include WebSupport

    ADDRESS = "alice new@example.orgé:x"

    def test_a_token_is_spent_once_with_its_data
        token = minted("alice")
        assert_equal 200, confirm(token)
        assert_equal ["alice", ADDRESS], reply["data"].values_at("user", "data")
        assert_equal 404, confirm(token)
        assert_equal "token_closed", reply["code"]
    end

    # Another purpose's token, a one-shot link, or a session cookie is
    # no token of this purpose, nor this token one of theirs.
    def test_a_token_is_its_purpose_s_alone
        token = minted("alice")
        others.each do |other|
            assert_refusal 404, "token_closed", confirm(other)
        end
        assert_refusal 404, "token_closed",
                       call(:post, "/session/link", { token: })
    end

    # Lapsed, or withdrawn by the user's sessions ended (a password
    # reset).
    def test_a_token_no_longer_open_is_refused
        old = issued("app.email", seconds: 60, now: Time.now - 61)
        assert_refusal 404, "token_closed", confirm(old)
        token = minted("alice")
        users.end_sessions!("alice")
        assert_refusal 404, "token_closed", confirm(token)
    end

    def test_a_token_is_made_within_bounds
        assert_raises(ArgumentError) { issued("app.Bad", seconds: 9) }
        assert_raises(ArgumentError) { issued("app.ok", seconds: 0) }
        assert_raises(ArgumentError) do
            issued("app.ok", seconds: Sesam::Tokens::LONGEST + 1)
        end
        assert_raises(ArgumentError) do
            issued("app.ok", seconds: 9, data: "\xFF".b)
        end
        assert_raises(Sesam::Users::Error) { minted("nobody") }
    end

    # A user with no password yet sets one only by a fresh proof: a
    # stale session held by someone else neither sets it nor comes out
    # of it as a fresh proof.
    def test_a_first_password_needs_a_fresh_proof
        old = session.cookie_for("alice", "/", how: "passkey",
                                               gens: gens_of("alice"),
                                               now: Time.now - 900)
        stale = { "HTTP_COOKIE" => "__Host-sesam_session=#{old[:value]}" }
        assert_equal 403, call(:put, "/session/password",
                               { password: "q" * 12 }, **stale)
        assert_equal "proof_required", reply["code"]
        refute users.password?("alice")
    end

    # A proof of the user's own, given within the
    # minute: not a marked session, not an older one, not a key.
    def test_a_proof_must_be_fresh
        signed_in_as_alice
        assert_equal 200, call(:post, "/proof")
        old = session.cookie_for("alice", "/", how: "password",
                                               gens: gens_of("alice"),
                                               now: Time.now - 120)
        stale = "__Host-sesam_session=#{old[:value]}"
        assert_equal 403, proof("HTTP_COOKIE" => stale)
        assert_equal "proof_required", reply["code"]
        assert_refusal 403, "proof_required",
                       proof("HTTP_AUTHORIZATION" => "Bearer #{ALICE}")
    end

    def test_a_marked_session_is_no_proof
        call(:post, "/as/alice", peer: LAN)
        assert_refusal 403, "proof_required", call(:post, "/proof")
    end

    private

    # What is no token of this purpose: a link's, another purpose's, a
    # session cookie.
    def others
        gens = gens_of("alice")
        [issued("link", data: "root"), issued("app.phone", seconds: 60),
         session.cookie_for("alice", "/", how: "password", gens:)[:value]]
    end

    def minted(name)
        data = Rack::Utils.escape(ADDRESS)
        call(:post, "/email/ask/#{name}?data=#{data}", peer: LAN)
        reply.dig("data", "token")
    end

    def issued(purpose, **)
        session.tokens.issue(purpose, "alice", store: @store, **)
    end

    def confirm(token) = call(:post, "/email/confirm", { token: }, peer: LAN)

    # The proof route from a fresh browser: no cookie but the one given.
    def proof(headers)
        clear_cookies
        call(:post, "/proof", **headers)
    end
end
