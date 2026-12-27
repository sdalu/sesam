# frozen_string_literal: true

require "web_support"

# A link asked for from the sign-in screen (recovery): by a login name
# or an email address, the same answer whether or not it names
# anyone; an invitation made and handed to the application to mail
# only for a user it can reach, and counted by address and by name.
class RecoveryTest < Minitest::Test
    include WebSupport

    ASKED = { "data" => { "asked" => true } }.freeze

    def setup
        super
        @given = { recovery: true }
        @profiles["alice"] = { email: "alice@example.org" }
    end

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
    # transaction that told sesam_recovery_asked.
    def test_the_link_is_handed_over_after_the_invitation_is_kept
        ask("alice")
        order = @told.map(&:first) & %i[asked invited]
        assert_equal %i[asked invited], order, "handed over before kept"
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
        app.define_method(:sesam_send_invitation) do |*|
            reached << mailed.pop(timeout: 5)
        end
        assert_equal 202, unwaited("alice")
        assert_empty reached, "the answer waited for the link"
        mailed << true
        app.settings.sesam.outbox.drain
        assert_equal [true], reached
    end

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

    private

    # Asked; what the tests read is written once the outbox ran
    # (WebSupport#call).
    def ask(who, peer: WAN) = call(:post, "/session/recover", { who: }, peer:)

    # Asked, the status read as soon as it is answered.
    def unwaited(who)
        post("https://#{HOST}/session/recover", JSON.generate(who:),
             from(WAN, "CONTENT_TYPE" => "application/json"))
        last_response.status
    end

    def invited = @told.select { it.first == :invited }.map { it.drop(1) }
end
