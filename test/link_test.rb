# frozen_string_literal: true

require "web_support"

# A one-shot link the application makes for a user: spent once, for a
# session marked so, which changes no way in.
class LinkTest < Minitest::Test
    include WebSupport

    def test_a_link_signs_its_user_in_once
        token = minted("alice")
        assert_equal 200, spend(token)
        assert_equal [:notify, "alice", :link_spent], @told.last
        call(:get, "/session")
        assert_equal ["alice", "link", "lan:#{LAN}"],
                     reply["data"].values_at("name", "how", "by")
        assert_equal 404, spend(token)
        assert_equal "token_closed", reply["code"]
    end

    # A link's session is marked: it sets no password.
    def test_a_link_s_session_changes_no_way_in
        spend(minted("alice"))
        assert_equal 403, call(:put, "/session/password",
                               { password: "z" * 12 })
        assert_equal "proof_required", reply["code"]
    end

    # Lapsed, withdrawn by the user's sessions ended, or no link at all.
    def test_a_link_no_longer_open_is_refused
        old = session.tokens.issue("link", "alice", data: "root",
                                                    store: @store,
                                                    now: Time.now - 901)
        assert_refusal 404, "token_closed", spend(old)
        ended = minted("alice")
        users.end_sessions!("alice")
        assert_refusal 404, "token_closed", spend(ended)
        assert_refusal 404, "token_closed", spend("garbage")
    end

    # A link is signed under a key of its own: no session cookie spends
    # as one, and no link admits as a session.
    def test_a_link_and_a_session_never_pass_for_each_other
        gens = gens_of("alice")
        cookie = session.cookie_for("alice", "/", how: "password",
                                                  gens:)[:value]
        assert_refusal 404, "token_closed", spend(cookie)
        token = minted("alice")
        assert_refusal 401, "sign_in_required",
                       call(:get, "/secret",
                            "HTTP_COOKIE" => "__Host-sesam_session=#{token}")
    end

    def test_a_link_names_a_user
        failed = assert_raises(Sesam::Users::Error) { minted("nobody") }
        assert_equal({ name: "nobody" }, failed.said.values)
    end

    # A link says who gave it: none is made by nobody.
    def test_a_link_names_who_gives_it
        [nil, ""].each do |by|
            assert_raises(ArgumentError) do
                Sesam::Web::LinkRoutes.new(nil).link_issued("alice", by:)
            end
        end
    end

    private

    def minted(name)
        call(:post, "/link/#{name}", peer: LAN)
        reply.dig("data", "token")
    end

    def spend(token) = call(:post, "/session/link", { token: })
end
