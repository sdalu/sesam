# frozen_string_literal: true

require "json_store_support"

# TOTP codes as an authenticator app makes them (RFC 6238), the shared
# secret sealed at rest, and each step used once.
class TotpTest < Minitest::Test
    include JsonStoreSupport

    # RFC 6238 Appendix B, SHA-1, 8 digits: the secret is the ASCII
    # "12345678901234567890".
    VECTORS = { 59 => "94287082", 1_111_111_109 => "07081804",
                1_111_111_111 => "14050471", 1_234_567_890 => "89005924",
                2_000_000_000 => "69279037",
                20_000_000_000 => "65353130" }.freeze

    def totp(**) = Sesam::Totp.new("k" * 32, issuer: "app", **)

    # An issuer given is copied: the caller changing theirs after
    # changes nothing the app is shown.
    def test_an_issuer_given_changes_nothing_after
        issuer = +"app"
        held = Sesam::Totp.new("k" * 32, issuer:)
        issuer << "x"
        assert_equal "app", held.issuer, "an issuer given changed"
        assert_predicate held.issuer, :frozen?
    end

    def test_the_codes_are_the_rfc_s
        secret = Sesam::Totp.base32("12345678901234567890")
        eight = totp(digits: 8)
        VECTORS.each do |time, code|
            assert_equal code, eight.code(secret, time / 30)
        end
    end

    def test_a_code_is_taken_within_a_step_either_side
        secret = totp.generate
        now = Time.at(1_800_000_000)
        step = totp.step(now)
        [-1, 0, 1].each do |off|
            assert_equal step + off,
                         totp.step_of(secret, totp.code(secret, step + off),
                                      now:)
        end
    end

    def test_a_code_further_off_or_malformed_is_none
        secret = totp.generate
        now = Time.at(1_800_000_000)
        assert_nil totp.step_of(secret, totp.code(secret, totp.step(now) + 2),
                                now:)
        assert_nil totp.step_of(secret, "12345", now:)
    end

    # Sealed for one user and under one key, it opens for no other
    # (tampered with, none), and holds no base32 in clear.
    def test_a_secret_is_sealed_for_its_user
        secret = totp.generate
        sealed = totp.seal("alice", secret)
        refute_includes sealed, secret
        assert_equal secret, totp.unseal("alice", sealed)
    end

    def test_a_secret_opens_for_no_one_else
        sealed = totp.seal("alice", totp.generate)
        assert_nil totp.unseal("bob", sealed)
        assert_nil Sesam::Totp.new("j" * 32, issuer: "app")
                              .unseal("alice", sealed)
        assert_nil totp.unseal("alice", tampered(sealed))
    end

    # `sealed` with its ciphertext's first character another.
    def tampered(sealed)
        version, id, nonce, text, tag = sealed.split(".")
        other = text[0] == "A" ? "B" : "A"
        [version, id, nonce, other + text[1..], tag].join(".")
    end

    # Settings no code could follow are refused at once, not at a
    # request.
    def test_degenerate_settings_are_refused
        [{ digits: 0 }, { digits: 9 }, { period: 0 }, { period: -30 }]
            .each do |bad|
                assert_raises(ArgumentError) { totp(**bad) }
            end
    end

    # A space is %20 throughout: an app reading the query as a URI's, not
    # a form's, would show a + as it is.
    def test_the_uri_names_the_issuer_and_the_user
        assert_equal "otpauth://totp/my%20app:alice?secret=ABC&issuer=" \
                     "my%20app&algorithm=SHA1&digits=6&period=30",
                     Sesam::Totp.new("k" * 32, issuer: "my app")
                                .uri("alice", "ABC")
    end

    def test_a_plus_in_the_issuer_stays_one
        assert_includes Sesam::Totp.new("k" * 32, issuer: "a+b c")
                                   .uri("alice", "ABC"),
                        "/a%2Bb%20c:alice?secret=ABC&issuer=a%2Bb%20c&"
    end

    # A step accepted, no code of it or before it counts again.
    def test_a_step_is_used_once
        Sesam::Users.new(@store).add("alice")
        totps = Sesam::Totps.new(@store)
        enrolled = totps.enrol("alice", "sealed")
        assert totps.spend!(enrolled, 10)
        refute totps.spend!(enrolled, 10)
        refute totps.spend!(enrolled, 9)
        assert totps.spend!(enrolled, 11)
        assert_raises(Sesam::Totps::Error) { totps.enrol("alice", "again") }
        assert_raises(Sesam::Totps::Error) { totps.enrol("ghost", "x") }
    end

    # Gone with its user: one added again under the name has none.
    def test_a_user_removed_takes_the_enrolment
        users = Sesam::Users.new(@store)
        users.add("alice")
        Sesam::Totps.new(@store).enrol("alice", "sealed")
        users.remove("alice")
        users.add("alice")
        assert_nil Sesam::Totps.new(@store).of("alice")
    end

    def test_a_file_of_format_4_has_no_enrolment
        old = Sesam::JsonStore::Disk.empty.merge(sesam: 4)
        old.delete(:totps)
        File.write(@path, JSON.generate(old))
        assert_empty @store.all(:totps)
    end
end
