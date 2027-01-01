# frozen_string_literal: true

require "cli_support"

# A passkey's last use, as the command line lists it.
class CLIPasskeyUsedTest < Minitest::Test
    include CLISupport

    def test_a_passkey_s_last_use_is_listed
        passkeys = Sesam::Passkeys.new(@store)
        passkeys.add("alice", id: "k", public_key: "pk", sign_count: 0,
                              label: "blue")
        passkeys.seen!(passkeys.find("alice", "k"), 1,
                       now: Time.local(2026, 3, 4))
        cli("passkey", "list", "alice")
        assert_match(/^k +\S+ +2026-03-04 +passkey +blue$/, out)
        cli("passkey", "list", "alice", "--json")
        assert_match(/\A2026-03-0/, json.first["used_at"])
    end
end
