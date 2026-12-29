# frozen_string_literal: true

require "securerandom"

require "held_notices"
require "web_support"

# The application's table of addresses, beside sesam's in the store's
# database, as README's example keeps it: made with alice's `address`
# in it, and her address read.
module EmailsTable
    def emails_table(address)
        @store.db.create_table(:emails) do
            String :user, primary_key: true
            String :address
            String :pending
            String :pending_address
        end
        @store.db[:emails].insert(user: "alice", address:)
    end

    def address = @store.db[:emails].where(user: "alice").get(:address)
end

# README's change of a mail address, run as written: its two routes
# taken from docs/fronts.md, on an application of their own and a Sequel
# store (the example reads the application's table through store.db)
# whichever store the suite runs on. The address asked is kept with
# its revision in the confirmation's transaction, the link mailed and
# the current address warned once that is kept; the link, spent as a
# change of :email_changed, sets the address only where its revision
# is still the newest asked, withdraws the recovery links mailed to
# the address it replaces, and the old address is told by README's
# notify once it is kept.
class ReadmeEmailChangeTest < Minitest::Test
    include WebSupport
    include HeldNotices
    include EmailsTable

    OLD = "alice@old.example.org"
    NEW = "alice@new.example.org"
    B = "alice@b.example.org"
    C = "alice@c.example.org"
    ASKED = "a change of address was asked from your account"

    # README's example: the ruby block that asks for a new address.
    EXAMPLE = File.read(File.expand_path("../docs/fronts.md", __dir__))
                  .split("```ruby\n")
                  .find { it.start_with?(%(put("/me/email") do)) }
                  .split("```").first.freeze

    def setup
        super
        @store = TestStore.sequel
        keyed("alice", ALICE)
        emails_table(OLD)
        @mails = []
        users.password!("alice", PASSWORD)
    end

    # README's routes and hooks, the mail they send written down, the
    # application bound with README's hooks below the suite's.
    def app
        @app ||= TestApp.plain(settings, @told, @profiles).tap do |built|
            built.const_set(:EmailChangeMail, mailing(@mails))
            built.class_eval(EXAMPLE, "docs/fronts.md")
            built.include(built::EmailChangeMail)
            built.set :base_url, "https://app.example.org"
            built.set :test_hooks, notified(built::EmailChangeHooks, @told)
        end
    end

    def test_a_link_sets_the_address
        asked = ask(NEW)
        assert_equal 200, call(:post, "/email/confirm", { token: asked })
        assert_equal NEW, address, "the address not set"
        assert_equal [OLD, "your address changed"], @mails.last,
                     "the old address not told"
    end

    # Two addresses asked and spent before the outbox runs the first
    # notice: each notice carries the address its own change replaced,
    # or would replace at the ask (sesam.tell), so each old address is
    # warned of its ask and told of its change once.
    def test_each_old_address_is_told_once
        held = held_back
        [B, C].each { call(:post, "/email/confirm", { token: ask(it) }) }
        @mails.clear
        held.each(&:call)
        assert_equal [[OLD, ASKED], [OLD, "your address changed"],
                      [B, ASKED], [B, "your address changed"]], @mails,
                     "an old address not told once"
    end

    def test_an_older_link_sets_nothing
        older = ask("alice@older.example.org")
        ask(NEW)
        assert_refusal 409, "change_conflict",
                       call(:post, "/email/confirm", { token: older })
        assert_equal OLD, address, "an older link set the address"
    end

    # The ask's kind is told where the application defines
    # notify, as this one does (TestApp.hooks).
    def test_the_ask_is_told
        ask(NEW)
        assert_includes @told, [:notify, "alice", :email_asked],
                        "the ask's kind not told"
    end

    # The ask's notice mails the address it would replace, while the
    # link mailed to the new one is still unspent: its owner is warned
    # of an ask they did not make.
    def test_the_ask_warns_the_current_address
        ask(NEW)
        assert_includes @mails, [OLD, ASKED], "the current address not warned"
    end

    # The ask's kind withdraws the links open then, asked once alice
    # is signed in (WebSupport#signed_in_as_alice sets her password by
    # Users#password!, which withdraws them too) and looked at before
    # the link mailed is spent (so does the spend).
    def test_the_ask_withdraws_the_recovery_links_open_then
        signed_in_as_alice
        link = users.invite("alice", recovery: true)
        assert_equal 202, call(:put, "/me/email",
                               { current: PASSWORD, email: NEW })
        assert_nil users.invitation(link),
                   "a link mailed to the old address still opens"
    end

    # A link asked between the ask and the spend went to the old address
    # too: the spend's own withdrawal closes it.
    def test_a_link_asked_after_the_ask_is_withdrawn_by_the_spend
        token = ask(NEW)
        link = users.invite("alice", recovery: true)
        assert_equal 200, call(:post, "/email/confirm", { token: })
        assert_nil users.invitation(link),
                   "a link asked after the ask still opens"
    end

    # A confirmation the application rolls back (changed) keeps
    # no revision and mails no link: both are the change's.
    def test_a_change_rolled_back_keeps_nothing
        hooks.define_method(:changed) { |_ctx, _, store| store.rollback! }
        signed_in_as_alice
        assert_refusal 409, "change_refused",
                       call(:put, "/me/email",
                            { current: PASSWORD, email: NEW })
        assert_nil @store.db[:emails].where(user: "alice").get(:pending),
                   "the revision kept though the change was rolled back"
        assert_empty @mails, "a link mailed for a change rolled back"
    end

    private

    # The mail README's routes and hook send (its EmailChangeMail),
    # written down.
    def mailing(mails)
        Module.new do
            define_method(:mail) { |to, text| mails << [to, text] }
            private :mail
        end
    end

    # README's hooks, its notify written down before it runs, as
    # TestApp.hooks's would be, and the suite's changed over them.
    def notified(hooks, told)
        Class.new(hooks) do
            define_method(:notify) do |ctx, name, kind, **data|
                told << [:notify, name, kind]
                super(ctx, name, kind, **data)
            end
        end
    end

    # A new address asked by alice, her password confirming it: the
    # token the link mailed to it carries.
    def ask(email)
        signed_in_as_alice
        assert_equal 202, call(:put, "/me/email",
                               { current: PASSWORD, email: })
        @mails.reverse.assoc(email).last[/#(.+)\z/, 1]
    end
end
