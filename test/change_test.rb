# frozen_string_literal: true

require "web_support"

# A change of a user's (Web::Change) is one transaction guarded by their
# ways generation as it was read: the guard renews it, so of two
# changes read at once only the first is kept, the other 409
# change_conflict with nothing of it kept. sesam_confirm! given a block
# runs the application's change there, after the confirmation.
class ChangeTest < Minitest::Test
    include WebSupport

    # What a Web::Request reaches of an application, nothing more.
    class Bare
        include Sesam::Web::Replies
        include Sesam::Web::Hooks

        attr_reader :request, :settings

        def initialize(sesam)
            @request = Struct.new(:env).new({})
            @settings = Struct.new(:sesam).new(sesam)
        end
    end

    def test_of_two_changes_read_at_once_the_second_conflicts
        first, second = Array.new(2) { change_of("alice") }
        first.commit { Sesam::Users.new(it).end_given!("alice") }
        given = users.gens("alice").given
        assert_conflict do
            second.commit { Sesam::Users.new(it).end_given!("alice") }
        end
        assert_equal given, users.gens("alice").given,
                     "a change that conflicted was kept"
    end

    def test_a_change_kept_renews_the_ways_generation
        ways = users.gens("alice").ways
        change_of("alice").commit { nil }
        refute_equal ways, users.gens("alice").ways,
                     "a change kept leaves the ways generation as it was"
    end

    def test_a_change_is_of_the_user_as_kept
        assert_equal "alice", change_of("ALICE").name
    end

    # A kind sesam's routes give is one of KINDS, so that one missing
    # from it fails at once rather than passing as the application's.
    def test_an_unlisted_kind_not_the_application_s_is_refused
        refused = assert_raises(ArgumentError) do
            change_of("alice", :email_asked)
        end
        assert_match(/no kind of sesam's/, refused.message,
                     "refused for another reason")
    end

    # A notice outside a Change (a one-shot link spent) is of a kind
    # of sesam's too, so that one missing from KINDS fails at once.
    def test_a_notice_of_an_unlisted_kind_is_refused
        request = bare_request
        refused = assert_raises(ArgumentError) do
            request.notify("alice", :email_asked)
        end
        assert_match(/no kind of sesam's/, refused.message,
                     "refused for another reason")
    end

    def test_a_kind_of_sesam_s_or_none_is_taken
        assert_equal :password_set, change_of("alice", :password_set).kind
        assert_nil change_of("alice").kind
    end

    def test_the_application_s_own_kind_is_taken_where_marked
        own = Sesam::Web::Change.applications!(:email_asked)
        assert_equal :email_asked, change_of("alice", own).kind
    end

    # A kind of sesam's marked as the application's (by a caller of
    # its own) still never passes as the application's.
    def test_a_kind_of_sesam_s_marked_as_the_application_s_is_refused
        own = Sesam::Web::Change.const_get(:Own).new(:password_set)
        refused = assert_raises(ArgumentError) do
            Sesam::Web::Change.kind!(own)
        end
        assert_match(/sesam's own/, refused.message,
                     "refused for another reason")
    end

    # The mark is Change's alone: only .applications! makes it.
    def test_the_application_s_mark_is_change_s_alone
        assert_raises(NameError, "Change::Own reachable outside Change") do
            Sesam::Web::Change::Own
        end
    end

    def test_the_confirmation_s_block_runs_in_its_transaction
        signed_in_as_alice
        changing
        assert_equal 200, call(:post, "/confirm/change", { current: PASSWORD })
        assert_equal "alice", reply.dig("data", "name")
        assert_includes @told, [:block, "alice", true],
                        "the block does not run in a transaction"
        assert_includes @told, [:changed, "alice", true]
    end

    def test_a_confirmation_refused_runs_no_block
        signed_in_as_alice
        changing
        assert_refusal 403, "current_password_refused",
                       call(:post, "/confirm/change", { current: "no" })
        refute(@told.any? { it.first == :block }, "the block ran")
    end

    private

    def assert_conflict(&)
        failed = assert_raises(Sesam::Web::Refused, &)
        assert_equal [409, :change_conflict], [failed.status, failed.code],
                     "a change read before another kept is not a conflict"
    end

    # A Web::Request of a Bare application, served with its Settings
    # as Request.of serves a bound one's.
    def bare_request
        bare = Bare.new(settings)
        Sesam::Web::Request.new(bare, bare.settings.sesam)
    end

    def change_of(name, kind = nil)
        request = bare_request
        Sesam::Web::Change.new(request, name, kind)
    end

    # POST /confirm/change: the caller confirmed, the block told.
    def changing
        told = @told
        app.post("/confirm/change") do
            name = sesam_confirm!(sesam_body, within: 60) do |user, store|
                told << [:block, user, store.in_transaction?]
            end
            sesam_answer({ name: })
        end
    end
end
