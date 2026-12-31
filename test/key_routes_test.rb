# frozen_string_literal: true

require "three_fronts"
require "web_support"

# A user's own API keys from a browser, where the application lets them
# (own_keys): listed, made with their secret shown once, removed; each
# change by a session, confirmed and told.
class KeyRoutesTest < Minitest::Test
    include WebSupport

    MADE = { current: PASSWORD, label: " my\nscript " }.freeze

    def setup
        super
        @given = { own_keys: true }
        users.unkey("alice", id_of("alice"))
        signed_in_as_alice
    end

    def test_a_key_made_is_shown_once
        assert_equal 201, call(:post, "/keys", MADE)
        made = reply["data"]
        assert_equal "myscript", made["label"]
        assert_equal [:notify, "alice", :key_added], @told.last
        assert_equal 200, call(:get, "/keys")
        assert_equal [made.except("secret")], reply["data"]
    end

    def test_a_key_made_signs_its_maker_in
        call(:post, "/keys", MADE)
        secret = reply.dig("data", "secret")
        clear_cookies
        assert_equal 200, call(:get, "/secret", **bearer(secret))
        assert_equal "alice", reply.dig("data", "who")
    end

    def test_a_label_is_cut_and_may_be_none
        call(:post, "/keys", { **MADE, label: "a" * 500 })
        assert_equal "a" * 60, reply.dig("data", "label")
        assert_equal 201, call(:post, "/keys", { current: PASSWORD })
        assert_nil reply.dig("data", "label")
    end

    def test_a_key_removed_opens_nothing
        call(:post, "/keys", MADE)
        id, secret = reply["data"].values_at("id", "secret")
        assert_equal 200, call(:delete, "/keys/#{id}", { current: PASSWORD })
        assert_equal id, reply.dig("data", "removed")
        assert_equal [:notify, "alice", :key_removed], @told.last
        clear_cookies
        assert_equal 401, call(:get, "/secret", **bearer(secret))
    end

    def test_neither_change_is_made_unconfirmed
        call(:post, "/keys", MADE)
        id = reply.dig("data", "id")
        [{}, { current: "not it at all" }].each do |body|
            assert_equal 403, call(:post, "/keys", body)
            assert_equal 403, call(:delete, "/keys/#{id}", body)
        end
        assert_equal [id], users.keys_of("alice").map(&:id)
    end

    # bruno's is said as one that is not there, before any proof is
    # asked, and stays; as is an id written another way.
    def test_a_key_not_theirs_is_unknown
        call(:post, "/keys", MADE)
        own = reply.dig("data", "id")
        [id_of("bruno"), "0#{own}", "x", "9" * 40].each do |id|
            assert_refusal 404, "key_unknown", call(:delete, "/keys/#{id}", {})
        end
        kept = %w[alice bruno].map { users.keys_of(it).size }
        assert_equal [1, 1], kept
    end

    def test_a_key_neither_lists_nor_changes_them
        clear_cookies
        held = bearer(BRUNO)
        users.password!("bruno", PASSWORD)
        assert_refusal 403, "session_required", call(:get, "/keys", **held)
        assert_refusal 403, "session_required",
                       call(:post, "/keys", MADE, **held)
        assert_refusal 403, "session_required",
                       call(:delete, "/keys/#{id_of("bruno")}", MADE, **held)
        assert_equal 1, users.keys_of("bruno").size
    end

    # A session given on their behalf (a link) reads them alone.
    def test_a_marked_session_lists_and_changes_none
        call(:post, "/keys", MADE)
        call(:post, "/link/alice")
        token = reply.dig("data", "token")
        clear_cookies
        call(:post, "/session/link", { token: })
        assert_equal 200, call(:get, "/keys")
        assert_equal 1, reply["data"].size
        assert_refusal 403, "proof_required", call(:post, "/keys", MADE)
    end

    def test_the_lan_has_none
        clear_cookies
        assert_refusal 403, "user_required", call(:get, "/keys", peer: LAN)
    end

    private

    def bearer(secret) = { "HTTP_AUTHORIZATION" => "Bearer #{secret}" }

    def id_of(name) = users.keys_of(name).first.id
end

# Off unless given, api_keys or not.
class KeyRoutesOffTest < Minitest::Test
    include ThreeFronts

    OWN = ->(*) { [200, {}, ["mine"]] }

    # The paths are the application's own then, on each front; with the
    # setting, sesam's.
    def test_without_the_setting_the_paths_are_the_application_s
        on_fronts(OWN, api_keys: true) do |front|
            assert_equal %w[mine mine mine], answers, front
        end
        on_fronts(OWN, api_keys: true, own_keys: true) do |front|
            assert_equal ["[]", "confirmation_required", "key_unknown"],
                         answers, front
        end
    end

    # Gated as any path of the application's.
    def test_the_application_s_is_gated
        on_fronts(OWN) do |front|
            assert_equal 401, call("GET", "/keys").status, front
        end
    end

    REFUSED = {
        /own_keys: one of/ => { own_keys: "yes" },
        /own_keys: true, and api_keys is false/ => { own_keys: true },
        /own_keys: true, and there is no session/ =>
            { own_keys: true, api_keys: true, session: nil, sign_in: [],
              passkey: nil, fresh_for: nil }
    }.freeze

    def test_what_would_do_nothing_is_refused
        REFUSED.each do |said, given|
            failed = assert_raises(Sesam::Settings::Error) { settings(**given) }
            assert_match said, failed.message
        end
    end

    private

    # What the three paths answer alice, signed in: the application's
    # word, else sesam's code, or its data.
    def answers
        cookie = signed_in[/\A[^;]*/]
        [%w[GET /keys], %w[POST /keys], %w[DELETE /keys/1]].map do |verb, path|
            got = call(verb, path, ({} unless verb == "GET"),
                       "HTTP_COOKIE" => cookie).body
            next got if got == "mine"
            said = JSON.parse(got)
            said["code"] || said["data"].to_json
        end
    end
end
