# frozen_string_literal: true

require "web_support"

# docs/users.md's samples for an administrator, run as they are written:
# an account taken back (Taking an account back), and a store restored
# from a backup (Restoring a backup), whose sessions, invitations and
# links ended since are open again until then.
class AccountSamplesTest < Minitest::Test
    include WebSupport

    GUIDE = File.read(File.expand_path("../docs/users.md", __dir__))

    # The Ruby samples of the guide's section `title`.
    def self.samples(title)
        GUIDE[/^## #{title}\n.*?(?=^## )/m]
            .scan(/^```ruby\n(.*?)^```/m).flatten
    end

    BACK = samples("Taking an account back").freeze
    RESTORED = samples("Restoring a backup").freeze

    def setup
        super
        users.password!("alice", PASSWORD)
        @own, @given = %w[password link].map { held(it) }
    end

    # Setting the password leaves both open: the sample's last two calls
    # end them.
    def test_an_account_taken_back_holds_no_session
        users.password!("alice", "n" * 12)
        assert_equal [true, true], open
        run_sample(BACK.fetch(0))
        assert_equal [false, false], open
        assert users.password_match?("alice", "another long password")
    end

    # A passkey and a key someone else added while they held it open
    # nothing any more.
    def test_an_account_taken_back_keeps_no_way_in_of_another_s
        passkeys = Sesam::Passkeys.new(@store)
        passkeys.add("alice", id: "c1", public_key: "pk", sign_count: 0,
                              label: "theirs")
        key = users.key("alice", label: "theirs")
        run_sample(BACK.fetch(0))
        refute access.allow?(from(WAN, "HTTP_AUTHORIZATION" => "Bearer #{key}"))
        assert_empty passkeys.of("alice")
    end

    # Nor a link sent before, an administrator's, still in a mailbox
    # someone else reads.
    def test_an_account_taken_back_opens_to_no_link_sent_before
        token = users.invite("alice")
        run_sample(BACK.fetch(0))
        assert_nil users.invitation(token)
    end

    def test_a_store_restored_holds_no_session_nor_invitation
        tokens = %w[alice bruno].map { users.invite(it) }
        run_sample(RESTORED.fetch(0))
        assert_equal [false, false], open
        assert_equal([nil, nil], tokens.map { users.invitation(it) })
    end

    # What the listing shows is what the calls beside it are given.
    def test_the_keys_and_the_passkeys_are_listed
        Sesam::Passkeys.new(@store).add("bruno", id: "c1", public_key: "pk",
                                                 sign_count: 0, label: "phone")
        said, = capture_io { run_sample(RESTORED.fetch(1)) }
        id = users.keys_of("alice").first.id
        assert_match(/^alice: key #{id}, /, said)
        assert_match(/^bruno: passkey c1, phone$/, said)
    end

    private

    # The sample run with `users` and `store` at hand.
    def run_sample(code) = instance_eval(code, "docs/users.md")

    attr_reader :store

    # A request bearing a session of alice's, given `how`.
    def held(how)
        by = "bruno" if how == "link"
        value = session.cookie_for("alice", "/", how:, by:,
                                                 gens: gens_of("alice"))[:value]
        from(WAN, "HTTP_COOKIE" => "__Host-sesam_session=#{value}")
    end

    # Whether each of alice's two sessions is still open.
    def open = [@own, @given].map { access.allow?(it) }
end
