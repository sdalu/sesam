# frozen_string_literal: true

require "web_support"
require "json_store_support"

# A passkey says whether its authenticator stores it (signing in
# without a name) or is a security key offered by its id; every one
# kept before said so, a database's and a file's alike.
class DiscoverableTest < Minitest::Test
    include WebSupport

    def test_a_security_key_is_registered_as_one
        @given = { second: %w[passkey] }
        signed_in_as_alice
        client = WebAuthn::FakeClient.new(ORIGIN)
        call(:post, "/passkeys/challenge",
             { current: PASSWORD, discoverable: false })
        assert_equal "discouraged",
                     reply.dig("data", "authenticatorSelection", "residentKey")
        made = client.create(challenge: reply.dig("data", "challenge"))
        assert_equal 201, call(:post, "/passkeys", { credential: made })
        assert_equal [false], listed
    end

    # A security key is a second factor: it signs no one in alone,
    # whatever its authenticator stored.
    def test_a_security_key_signs_no_one_in_alone
        client = security_key
        clear_cookies
        call(:post, "/session/challenge")
        got = client.get(challenge: reply.dig("data", "challenge"),
                         user_verified: true)
        assert_equal 403, call(:post, "/session", { credential: got })
        assert_equal "passkey_refused", reply["code"]
    end

    def test_a_passkey_is_stored_by_default
        Sesam::Passkeys.new(@store).add("alice", id: "c1", public_key: "pk",
                                                 sign_count: 0, label: nil)
        assert Sesam::Passkeys.new(@store).find("alice", "c1").discoverable
    end

    def test_a_database_s_passkeys_were_stored
        db = at_five
        db[:users].insert(name: "alice", created_at: 0, sessions_since: 0)
        db[:passkeys].insert(id: "p1", user: "alice", public_key: "pk",
                             created_at: 0)
        Sesam.migrate(db)
        assert_equal [true], db[:passkeys].select_map(:discoverable)
        at_five(db)
        refute_includes db[:passkeys].columns, :discoverable
    end

    def test_a_file_s_passkeys_were_stored
        Dir.mktmpdir do |dir|
            path = File.join(dir, "sesam.json")
            old = Sesam::JsonStore::Disk.empty.merge(sesam: 3)
            old[:passkeys] = [{ id: "p1", user: "a", public_key: "pk",
                                sign_count: 0, label: nil, created_at: 0 }]
            File.write(path, JSON.generate(old))
            store = Sesam::JsonStore.new(path)
            assert store.first(:passkeys, id: "p1")[:discoverable]
        end
    end

    private

    # alice signed in, a security key of hers registered (passkeys
    # asked second, where alone it serves): its client.
    def security_key
        @given = { second: %w[passkey] }
        signed_in_as_alice
        client = WebAuthn::FakeClient.new(ORIGIN)
        call(:post, "/passkeys/challenge",
             { current: PASSWORD, discoverable: false })
        made = client.create(challenge: reply.dig("data", "challenge"))
        call(:post, "/passkeys", { credential: made })
        client
    end

    def listed
        call(:get, "/passkeys")
        reply["data"].map { it["discoverable"] }
    end

    # A database at migration 5, the one before the column.
    def at_five(db = Sequel.sqlite)
        Sequel::Migrator.run(db, Sesam::Schema::DIRECTORY,
                             target: 5, table: Sesam::Schema::TABLE)
        db
    end
end
