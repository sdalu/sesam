# frozen_string_literal: true

require "web_support"

# What every recovery test sets up and asks alike: recovery on, alice
# reachable by her address.
module RecoveryAsking
    include WebSupport

    def setup
        super
        @given = { recovery: {} }
        @profiles["alice"] = { email: "alice@example.org" }
    end

    private

    # Asked; what the tests read is written once the outbox ran
    # (WebSupport#call).
    def ask(who, peer: WAN) = call(:post, "/session/recover", { who: }, peer:)

    # The hand-over doing `block` with what it is given, then handed
    # (true).
    def handing(&block)
        app.define_method(:sesam_send_invitation) do |*given|
            block.call(*given)
            true
        end
    end

    # The invitations a read from another thread finds within a
    # second; nil where it waits on a transaction still open (one
    # connection to the database, one lock to the file).
    def committed_invites
        Thread.new { @store.count(:invites) }.join(1)&.value
    end
end

# A link asked for from the sign-in screen (recovery): by a login name
# or an email address, the same answer whether or not it names
# anyone; an invitation made and handed to the application to mail
# only for a user it can reach, and counted by address and by name.
class RecoveryTest < Minitest::Test
    include RecoveryAsking

    ASKED = { "data" => { "asked" => true } }.freeze

    def test_off_unless_said
        @given = {}
        assert_equal 404, ask("alice")
        assert_equal "recovery_off", reply["code"]
    end

    def test_by_name_a_link_is_handed_over
        assert_equal 202, ask("alice")
        assert_equal ASKED, reply
        name, token = invited.first
        assert_equal "alice", name
        assert_equal "alice", users.invitation(token).user
    end

    def test_by_email_the_same
        ask("alice@example.org")
        assert_equal ["alice"], invited.map(&:first)
    end

    # Nobody, or somebody with no address: the same answer, nothing
    # left open (an open invitation of theirs stays theirs).
    def test_nobody_and_the_unreachable_get_the_same_answer
        open = users.invite("bruno")
        [ask("carol"), ask("bruno")].each { assert_equal 202, it }
        assert_equal ASKED, reply
        refute_nil users.invitation(open)
        assert_equal 1, @store.count(:invites)
    end

    def test_a_link_lasts_an_hour
        ask("alice")
        token = invited.first.last
        lapse = users.invitation(token).expires_at - Time.now
        assert_in_delta 3600, lapse, 5
    end

    # A name is mailed three times a window at most, silently: the
    # answer the same, no more mail. Each link is spent before the next
    # ask, since none is made over one still open.
    def test_a_name_is_mailed_three_times_a_window
        5.times do |round|
            assert_equal 202, ask("alice", peer: "198.51.100.#{round}")
            invited.each { users.accept_invitation(it.last) }
        end
        assert_equal 3, invited.size
    end

    # An ask a later count fails on (the day's, raising) keeps no
    # count by name: the next asks are counted from zero, three of
    # them mailed in the window.
    def test_an_ask_a_count_fails_on_keeps_no_count
        daily = app.settings.sesam.recovery_daily
        daily.stub(:attempt!, ->(*, **) { raise IOError, "no count" }) do
            capture_io { ask("alice") }
        end
        3.times { asked_and_spent(it) }
        assert_equal 3, invited.size, "the failed ask kept its count"
    end

    # An address asks twenty times a window, then waits.
    def test_an_address_asks_twenty_times_a_window
        20.times { ask("carol#{it}") }
        assert_equal 429, ask("alice")
        assert_equal "too_many_tries", reply["code"]
    end

    # The sign-in screen learns it from a 401: `recover` among the ways.
    def test_a_refusal_says_a_link_may_be_asked_for
        call(:get, "/secret")
        assert_equal "password passkey recover",
                     last_response.headers["X-App-Sign-In"]
    end

    # A link handed over is told, in the invitation's transaction; one
    # for nobody, or for the unreachable, not.
    def test_a_link_handed_over_is_told
        ask("carol")
        ask("bruno")
        ask("alice")
        asked = @told.select { it.first == :asked }
        assert_equal [[:asked, "alice", true]], asked
    end

    # Nobody is handed a link the application cannot reach them by.
    def test_the_unreachable_are_handed_nothing
        ask("bruno")
        assert_empty invited, "a link was handed to a user with no address"
    end

    # The link is handed over once its invitation is kept: after the
    # transaction that told sesam_recovery_asked, its row committed,
    # which a read from another thread then sees at once rather than
    # waiting on a transaction still open.
    def test_the_link_is_handed_over_after_the_invitation_is_kept
        seen = []
        handing do |*given|
            seen << committed_invites
            @told << [:invited, *given]
        end
        ask("alice")
        order = @told.map(&:first) & %i[asked invited]
        assert_equal %i[asked invited], order, "handed over before kept"
        assert_equal [1], seen, "handed over before its row was committed"
    end

    # Who is named is looked up off the request, so that its answer
    # costs the same work whoever is named.
    def test_who_is_named_is_looked_up_off_the_request
        threads = []
        app.define_method(:sesam_named) do |*|
            threads << Thread.current
            nil
        end
        ask("alice@example.org")
        refute_empty threads, "sesam_named was not asked"
        refute_includes threads, Thread.current, "looked up on the request"
    end

    # The answer does not wait for the link: a mail takes its time only
    # for a user who exists.
    def test_the_answer_does_not_wait_for_the_link
        mailed = Thread::Queue.new
        reached = []
        handing { reached << mailed.pop(timeout: 5) }
        assert_equal 202, unwaited("alice")
        assert_empty reached, "the answer waited for the link"
        mailed << true
        app.settings.sesam.outbox.drain
        assert_equal [true], reached
    end

    private

    # Asked, the status read as soon as it is answered.
    def unwaited(who)
        post("https://#{HOST}/session/recover", JSON.generate(who:),
             from(WAN, "CONTENT_TYPE" => "application/json"))
        last_response.status
    end

    def invited = @told.select { it.first == :invited }.map { it.drop(1) }

    # alice asked for from an address of its own, so that the count by
    # address plays no part, and the links mailed spent.
    def asked_and_spent(round)
        ask("alice", peer: "198.51.100.#{round}")
        invited.each { users.accept_invitation(it.last) }
    end
end

# A hand-over that does not return, failed or cut by the outbox's
# timeout: its invitation withdrawn, so that no open link stands for
# one maybe never mailed, which would hold back the next ask.
class RecoveryHandOverTest < Minitest::Test
    include RecoveryAsking

    # A hand-over that fails is said on the server's output, its
    # invitation withdrawn: no open link stands for one never mailed,
    # which would hold back the next ask. The answer was given already.
    def test_a_hand_over_that_fails_is_said
        app.define_method(:sesam_send_invitation) do |*|
            raise IOError, "no mail"
        end
        assert_output(nil, /no link for alice: IOError/) do
            assert_equal 202, ask("alice")
        end
        assert_equal 0, @store.count(:invites),
                     "a failed hand-over left its invitation open"
    end

    # Only true says the link was handed: any other result (a default
    # no-op's nil, a forgotten return) withdraws it as a failure does,
    # said by the hook and the result's class, so the user may ask
    # again at once rather than wait out a link nobody received.
    def test_a_hand_over_not_returning_true_leaves_no_invitation
        sent = []
        app.define_method(:sesam_send_invitation) do |_, token|
            sent << token
            nil
        end
        said = /alice: sesam_send_invitation returned NilClass/
        assert_output(nil, said) { ask("alice") }
        assert_equal 0, @store.count(:invites), "a nil kept its link"
        capture_io { ask("alice") }
        assert_equal 2, sent.size, "the next ask mailed no new link"
    end

    # A link withdrawn mailed nothing: its ask is not counted by name,
    # so that hand-overs failing do not hold the user's recovery back
    # for the window, then for the day.
    def test_a_hand_over_not_returning_true_is_not_counted_by_name
        app.define_method(:sesam_send_invitation) { |*| false }
        capture_io { 3.times { ask("alice") } }
        sent = []
        handing { |name, _| sent << name }
        capture_io { ask("alice") }
        assert_equal ["alice"], sent, "failed hand-overs spent the window"
    end

    def test_a_hand_over_returning_true_keeps_its_invitation
        handing { nil }
        assert_output(nil, "") { ask("alice") }
        assert_equal 1, @store.count(:invites),
                     "a hand-over returning true was withdrawn"
    end

    # A link kept whose transaction then fails (an after_commit of
    # sesam_recovery_asked's raising) is never handed over: withdrawn
    # as a failed hand-over's is, the next ask mailing a new one.
    def test_a_link_failing_after_its_commit_leaves_no_invitation
        failing_after_commit_once
        capture_io { ask("alice") }
        assert_equal 0, @store.count(:invites),
                     "a link never handed over was kept"
        sent = []
        handing { |_, token| sent << token }
        ask("alice")
        assert_equal 1, sent.size, "the next ask mailed no link"
    end

    # A hand-over the outbox cuts (outbox_timeout: Timeout's own
    # exception, no StandardError) withdraws its invitation as a failed
    # one does: the next ask mails a new link rather than finding the
    # cut one open for as long as a link lasts.
    def test_a_hand_over_cut_by_the_outbox_s_timeout_leaves_no_invitation
        @given = { recovery: {}, outbox_timeout: 1 }
        sent = cut_once
        capture_io { ask("alice") }
        assert_equal 0, @store.count(:invites),
                     "a cut hand-over left its invitation open"
        ask("alice")
        assert_equal 2, sent.size, "the next ask mailed no new link"
    end

    private

    # A hand-over waiting past the outbox's timeout the first time,
    # instant after; the tokens it was given.
    def cut_once
        sent = []
        never = Thread::Queue.new
        handing do |_, token|
            sent << token
            never.pop(timeout: 5) if sent.one?
        end
        sent
    end

    # The transaction telling sesam_recovery_asked failing after its
    # commit the first time, an after_commit of the hook's raising.
    def failing_after_commit_once
        raising = [true]
        app.define_method(:sesam_recovery_asked) do |_, store|
            store.after_commit { raise IOError, "no audit" if raising.pop }
        end
    end
end
