# frozen_string_literal: true

require "test_helper"
require "sesam/import"

# What an application's users held before sesam, imported as it is kept:
# a password's hash and a key's digest made elsewhere open as they did.
class ImportTest < Minitest::Test
    Users = Sesam::Users
    Import = Sesam::Import
    PASSWORD = "short"
    KEY = "ABCD-made.elsewhere_0123456789"
    NOW = Time.new(2025, 3, 4, 5, 6)

    def setup
        @store = TestStore.fresh
        @users = Users.new(@store)
        @users.add("alice")
        @users.add("bruno")
        @import = Import.new(@store)
    end

    # scrypt as OpenSSL alone makes it, none of sesam's code in it.
    def elsewhere(password = PASSWORD, length: 32, n: 1024)
        salt = "0123456789abcdef"
        hash = OpenSSL::KDF.scrypt(password, salt:, N: n, r: 8, p: 1, length:)
        ["scrypt", n, 8, 1, [salt].pack("m0"), [hash].pack("m0")].join("$")
    end

    def digest(key = KEY) = OpenSSL::Digest.hexdigest("SHA256", key)

    def test_a_password_made_elsewhere_signs_in
        assert_equal true, @import.password("Alice", elsewhere)
        assert @users.password_match?("alice", PASSWORD)
        refute @users.password_match?("alice", "another")
    end

    def test_a_password_set_already_is_left
        @import.password("alice", elsewhere)
        @users.password!("alice", "a changed password")
        assert_equal false, @import.password("alice", elsewhere)
        assert @users.password_match?("alice", "a changed password")
    end

    # A way in changed: what waits between two calls closes, and the
    # recovery links go.
    def test_a_password_imported_is_a_change_of_a_way_in
        ways = @users.gens("alice").ways
        @users.invite("alice", seconds: 60, recovery: true)
        @import.password("alice", elsewhere)
        refute_equal ways, @users.gens("alice").ways
        refute @users.recovering?("alice")
    end

    # Each would be kept and match no password.
    def test_a_hash_no_password_would_match_is_refused
        [nil, "", PASSWORD, "$2b$12$abcdefghijklmnopqrstuv",
         elsewhere(length: 64), "#{elsewhere}$", "#{elsewhere}\n",
         *misshapen(*elsewhere.split("$"))].each do |given|
            assert_raises(Import::Error, given.inspect) do
                @import.password("alice", given)
            end
        end
        refute @users.password?("alice")
    end

    def test_a_refusal_does_not_show_what_was_given
        given = elsewhere(length: 64)
        [-> { @import.password("alice", given) },
         -> { @import.key("alice", KEY) }].each do |call|
            said = assert_raises(Import::Error, &call).message
            refute_includes said, given.split("$").last
            refute_includes said, KEY
        end
    end

    def test_a_key_made_elsewhere_opens_as_its_user_s
        assert_equal true, @import.key("Alice", digest.upcase,
                                       label: :script, now: NOW)
        assert_equal "alice", @users.key_identity(KEY).name
        kept = @users.keys_of("alice").fetch(0)
        assert_equal ["script", NOW], [kept.label, kept.created_at]
    end

    def test_a_key_imported_again_is_left
        @import.key("alice", digest, label: "first")
        assert_equal false, @import.key("alice", digest, label: "second")
        assert_equal ["first"], @users.keys_of("alice").map(&:label)
    end

    def test_a_key_another_user_holds_is_refused
        @import.key("alice", digest)
        assert_raises(Import::Error) { @import.key("bruno", digest) }
        assert_equal "alice", @users.key_owner(KEY)
    end

    def test_what_is_no_digest_is_refused
        [nil, KEY, digest[1..], "#{digest}\n", "g" * 64].each do |given|
            assert_raises(Import::Error, given.inspect) do
                @import.key("alice", given)
            end
        end
        assert_empty @users.keys_of("alice")
    end

    def test_a_name_no_user_has_is_refused
        [-> { @import.password("carol", elsewhere) },
         -> { @import.key("carol", digest) }].each do |call|
            error = assert_raises(Users::Error, &call)
            assert_equal :user_unknown, error.said.code
        end
    end

    # The whole import kept or none of it, in the application's own
    # transaction.
    def test_an_import_is_undone_with_the_transaction_around_it
        assert_raises(Import::Error) do
            @store.transaction do
                @import.password("alice", elsewhere)
                @import.key("alice", digest)
                @import.key("bruno", "none")
            end
        end
        refute @users.password?("alice")
        assert_empty @users.keys_of("alice")
    end

    # Bytes no text are said as any other that is no hash, so that one
    # bad row stops no import.
    def test_bytes_that_are_no_text_are_refused_alike
        assert_raises(Import::Error) { @import.password("alice", "scrypt$\xFF") }
        assert_raises(Import::Error) { @import.key("alice", "\xFF") }
    end

    private

    # The fields of a hash, one of them each time not as sesam reads it:
    # a cost out of bounds, a salt that is empty or no base64, a hash
    # unpadded or in the URL's alphabet.
    def misshapen(kind, cost, *rest, salt, hash)
        [[512, salt, hash], [cost, "", hash], [cost, "é", hash],
         [cost, salt, hash.delete("=")],
         [cost, salt, "-_#{hash[2..]}"]].map do |n, with, made|
            [kind, n, *rest, with, made].join("$")
        end
    end
end
