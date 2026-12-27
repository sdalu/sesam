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
        assert_equal "alice", change_of("ALICE").user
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
        assert_equal 403, call(:post, "/confirm/change", { current: "no" })
        refute(@told.any? { it.first == :block }, "the block ran")
    end

    private

    def assert_conflict(&)
        failed = assert_raises(Sesam::Web::Refused, &)
        assert_equal [409, :change_conflict], [failed.status, failed.code],
                     "a change read before another kept is not a conflict"
    end

    def change_of(name)
        request = Sesam::Web::Request.new(Bare.new(settings))
        Sesam::Web::Change.new(request, name)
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
