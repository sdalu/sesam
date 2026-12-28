# frozen_string_literal: true

require "web_support"

# Two changes of the caller's own in one request (sesam.confirm!'s
# block, twice): the first renews their ways generation, and the
# request then holds the renewed one, so that the second is guarded
# against what the first left rather than refused as a conflict with
# it. Both are kept. What the first left is read back from the user's
# row, so a block renewing a generation itself (an unguarded
# Users#password!) leaves the second guarded alike; a block ending the
# caller's own sessions leaves a caller with no session, whom the
# second change answers as the gate would.
class ConfirmTwiceTest < Minitest::Test
    include WebSupport

    NEW_PASSWORD = "another long password"

    def setup
        super
        signed_in_as_alice
    end

    def test_two_changes_in_one_request_are_both_kept
        assert_equal 200, call(:post, "/own/twice", { current: PASSWORD }),
                     "the second change of one request refused"
        assert_equal %w[first second], @told.grep(String),
                     "both changes not kept"
    end

    def test_a_block_renewing_a_generation_leaves_the_second_kept
        assert_equal 200, call(:post, "/own/password-twice",
                               { current: PASSWORD }),
                     "the second change refused after Users#password!"
        assert_equal %w[second], @told.grep(String), "the second not kept"
    end

    def test_a_block_ending_the_sessions_leaves_no_session
        assert_equal 401, call(:post, "/own/end-twice",
                               { current: PASSWORD }),
                     "the second change not answered as no session"
        assert_equal "sign_in_required", reply["code"]
        assert_empty @told.grep(String), "the second kept with no session"
    end

    def app
        @app ||= super.tap do |built|
            twice_route(built, @told)
            password_twice_route(built, @told)
            end_twice_route(built, @told)
        end
    end

    private

    # POST /own/twice: two changes confirmed by the one body, each
    # written down once kept.
    def twice_route(built, told)
        built.post("/own/twice") do
            body = sesam.body
            %w[first second].each do |which|
                sesam.confirm!(body) do |_, store|
                    store.after_commit { told << which }
                end
            end
            sesam.answer({})
        end
    end

    # POST /own/password-twice: a first change setting the password
    # itself (Users#password!, which renews the ways generation), then
    # a second confirmed by the new one.
    def password_twice_route(built, told)
        built.post("/own/password-twice") do
            sesam.confirm!(sesam.body) do |user, store|
                sesam.settings.users_in(store).password!(user, NEW_PASSWORD)
            end
            sesam.confirm!({ "current" => NEW_PASSWORD }) do |_, store|
                store.after_commit { told << "second" }
            end
            sesam.answer({})
        end
    end

    # POST /own/end-twice: a first change ending the caller's own
    # sessions, then a second.
    def end_twice_route(built, told)
        built.post("/own/end-twice") do
            body = sesam.body
            sesam.confirm!(body) do |user, store|
                sesam.settings.users_in(store).end_sessions!(user)
            end
            sesam.confirm!(body) do |_, store|
                store.after_commit { told << "second" }
            end
            sesam.answer({})
        end
    end
end
