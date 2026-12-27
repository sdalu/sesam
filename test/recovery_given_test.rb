# frozen_string_literal: true

require "delegate"

require "web_support"

# A link asked for from the sign-in screen issues nothing while the
# user holds an open invitation an administrator gave them: the link
# would withdraw it, and an administrator's invitation is the answer to
# what the mailbox cannot fix. The answer is the same as always, so
# that it tells nothing.
class RecoveryGivenTest < Minitest::Test
    include WebSupport

    def setup
        super
        @given = { recovery: true }
        @profiles["alice"] = { email: "alice@example.org" }
    end

    def test_an_administrator_s_invitation_is_left_alone
        given = users.invite("alice")
        assert_equal 202, call(:post, "/session/recover", { who: "alice" })
        assert_equal({ "data" => { "asked" => true } }, reply)
        refute_nil users.invitation(given), "the invitation was replaced"
        assert_equal 1, @store.count(:invites)
        assert_empty @told.select { it.first == :invited }, "a link was mailed"
    end

    # A recovery link of theirs still open is left alone, nothing
    # mailed: their mailbox holds one that works.
    def test_an_open_recovery_link_is_left_alone
        link = users.invite("alice", recovery: true)
        call(:post, "/session/recover", { who: "alice" })
        refute_nil users.invitation(link), "the open link was replaced"
        assert_equal(0, @told.count { it.first == :invited })
    end

    # An administrator's invitation issued while the link is being
    # asked for, just before its transaction: the check is inside it.
    def test_one_issued_meanwhile_is_left_alone_too
        racing = Racing.new(@store)
        @given[:store] = ->(&block) { block.call(racing) }
        call(:post, "/session/recover", { who: "alice" })
        assert_equal 1, @store.count(:invites, recovery: false),
                     "the invitation issued meanwhile was replaced"
        assert_empty @told.select { it.first == :invited }, "a link was mailed"
    end

    # Users#invite issues no recovery link, and runs no block, over an
    # administrator's invitation still open.
    def test_users_issue_no_link_over_a_given_invitation
        given = users.invite("alice")
        ran = false
        assert_nil users.invite("alice", recovery: true) { ran = true }
        refute ran, "the block ran"
        refute_nil users.invitation(given), "the invitation was replaced"
    end

    # A recovery link asked at once on another worker, issued just
    # before this one's transaction: the check is inside it, and this
    # ask issues nothing, rather than withdraw the link just mailed.
    def test_a_link_issued_meanwhile_is_left_alone
        racing = Racing.new(@store, recovery: true)
        @given[:store] = ->(&block) { block.call(racing) }
        call(:post, "/session/recover", { who: "alice" })
        assert_equal 1, @store.count(:invites, recovery: true)
        assert_empty @told.select { it.first == :invited },
                     "a second link mailed, withdrawing the first"
    end

    # Users#invite issues no recovery link, and runs no block, over a
    # recovery link still open.
    def test_users_issue_no_link_over_an_open_link
        link = users.invite("alice", recovery: true)
        ran = false
        assert_nil users.invite("alice", recovery: true) { ran = true }
        refute ran, "the block ran"
        refute_nil users.invitation(link), "the open link was replaced"
    end

    # A store on which an invitation for alice (an administrator's, or
    # a recovery link where said) is issued just before the first
    # transaction opens, as one issued between a check made before it
    # and the issue would be.
    class Racing < SimpleDelegator
        def initialize(store, recovery: false)
            super(store)
            @recovery = recovery
        end

        def transaction(...)
            unless @raced
                @raced = true
                Sesam::Users.new(__getobj__)
                            .invite("alice", recovery: @recovery)
            end
            __getobj__.transaction(...)
        end
    end
end
