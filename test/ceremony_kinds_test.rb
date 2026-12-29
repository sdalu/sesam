# frozen_string_literal: true

require "three_fronts"
# fake_client reaches for Forwardable without requiring it.
require "forwardable"
require "webauthn/fake_client"

# Each kind of ceremony has a cookie of its own: a challenge asked in
# one tab (a sign-in page's, as it loads) closes none of another kind
# open in the next, and an answer drops the cookie of its own ceremony
# alone.
class CeremonyKindsTest < Minitest::Test
    include ThreeFronts

    SECOND = { second: %w[passkey] }.freeze
    CLOSED = [422, "ceremony_closed"].freeze

    # An answer's response: none, no Hash, or a clientDataJSON that is
    # no base64url, no JSON (bytes, a text cut) or no Hash.
    UNREADABLE = [nil, "x", [],
                  *%w[% _w eyI W10].map { { clientDataJSON: it } }].freeze

    def test_a_sign_in_s_challenge_closes_no_registration
        on_each do |front|
            made = begun(discoverable: true)
            sent("POST", "/session/challenge", {})
            got = sent("POST", "/passkeys", { credential: made })
            assert_equal 201, got.status, "#{front}: #{got.body}"
            assert_equal %w[sign_in], held, "#{front}: the cookies left"
        end
    end

    # A passkey's registration and a security key's, answered by one
    # route: the answer's own ceremony is taken, whichever began last.
    # The other ends with the way in changed, as any begun before does.
    def test_each_of_two_registrations_open_is_answered
        [true, false].product([true, false]).each do |first, answered|
            on_each do |front|
                own, other = both_begun(first).values_at(answered, !answered)
                got = sent("POST", "/passkeys", { credential: own })
                assert_equal [201, [answered]], [got.status, stored], front
                got = sent("POST", "/passkeys", { credential: other })
                assert_equal CLOSED, said(got), front
            end
        end
    end

    # A refused answer spends the ceremony it is about, and no other.
    def test_a_refusal_drops_the_ceremony_it_was_about
        on_each do |front|
            key = begun(discoverable: false)
            unverified = begun(discoverable: true, user_verified: false)
            got = sent("POST", "/passkeys", { credential: unverified })
            assert_equal [422, "passkey_not_registered"], said(got), front
            assert_equal %w[register_key], held, front
            got = sent("POST", "/passkeys", { credential: key })
            assert_equal 201, got.status, "#{front}: #{got.body}"
        end
    end

    # An answer saying no challenge that can be read is refused, with
    # both registrations open.
    def test_an_answer_that_cannot_be_read_is_refused
        UNREADABLE.each do |response|
            on_each do |front|
                [true, false].each { begun(discoverable: it) }
                got = sent("POST", "/passkeys", { credential: { response: } })
                assert_equal [422, "passkey_not_registered"], said(got),
                             "#{front} #{response.inspect}"
                assert_equal %w[register_key], held, front
            end
        end
    end

    # Two of one kind share a cookie: the later is the one open.
    def test_the_later_of_two_of_a_kind_is_the_one_open
        on_each do |front|
            earlier = begun(discoverable: true)
            begun(discoverable: true)
            got = sent("POST", "/passkeys", { credential: earlier })
            assert_equal [422, "passkey_not_registered"], said(got), front
            got = sent("POST", "/passkeys", { credential: earlier })
            assert_equal CLOSED, said(got), front
        end
    end

    private

    # The block given each front, alice signed in there (@jar, the
    # cookies her browser holds).
    def on_each
        on_fronts(->(*) { [200, {}, ["open"]] }, **SECOND) do |front|
            @jar = {}
            sent("POST", "/session/password",
                 { name: "alice", password: PASSWORD })
            yield front
        end
    end

    # A registration's challenge asked, and the answer of a new
    # authenticator to it.
    def begun(discoverable:, user_verified: true)
        got = sent("POST", "/passkeys/challenge",
                   { current: PASSWORD, discoverable: })
        assert_equal 200, got.status, got.body
        challenge = JSON.parse(got.body).dig("data", "challenge")
        WebAuthn::FakeClient.new(ORIGIN).create(challenge:, user_verified:)
    end

    # Both registrations begun, a passkey's (true) first or not: the
    # answer to each.
    def both_begun(first)
        [first, !first].to_h { [it, begun(discoverable: it)] }
    end

    # A call sending the browser's cookies, those it answers kept, one
    # emptied dropped.
    def sent(verb, path, body)
        got = call(verb, path, body,
                   "HTTP_COOKIE" => @jar.map { it.join("=") }.join("; "))
        lines = Array(got.headers["set-cookie"]).flat_map { it.split("\n") }
        @jar.merge!(lines.to_h { it[/\A[^;]*/].split("=", 2) })
        @jar.delete_if { |_, value| value.empty? }
        got
    end

    # The kinds whose ceremony's cookie the browser holds.
    def held
        @jar.keys.filter_map do |name|
            name[/\A__Host-sesam_ceremony_?(.*)\z/, 1]
        end
    end

    # Whether each of alice's passkeys is discoverable.
    def stored
        @store.all(:passkeys, user: "alice").map { it[:discoverable] }
    end
end
