# frozen_string_literal: true

require "three_fronts"

# What the tests of a block left early share: an application's one
# route on each front, which runs `change` (confirm!'s, spend!'s) with
# a block that writes (alice's created_at) then does `leaving`.
module LeavingBlocks
    include ThreeFronts

    WRITTEN = 1_111

    # What a change and its notice told, and what `changed` runs.
    class Noting < Sesam::Web::Hooks
        def initialize(told, changed = -> {})
            super()
            @told = told
            @changed = changed
        end

        def changed(_ctx, change, _store)
            @told << [:changed, change.kind]
            @changed.call
        end

        def notify(_ctx, _name, kind, **) = @told << [:notify, kind]
    end

    def setup
        super
        @told ||= []
        @told.clear
        @link = users.invite("alice", recovery: true)
    end

    private

    def users = Sesam::Users.new(@store)

    # `change` run on each front with a block writing, then doing
    # `leaving`.
    def on_leaving(change, leaving, hooks: Noting.new(@told), &)
        route = lambda do |api, _env, way|
            change.call(api) do |store|
                store.update(:users, { created_at: WRITTEN }, name: "alice")
                leaving.call(way)
            end
            api.answer({ done: true })
            [200, {}, ["done"]]
        end
        on_fronts(route, hooks:, &)
    end

    # The answer to alice's POST of `body`, the outbox drained.
    def post(body)
        cookie = signed_in[/\A[^;]*/]
        call("POST", "/change", body, "HTTP_COOKIE" => cookie)
    end

    # The Sesam::Error the block raises, saying `said`; nothing of the
    # change kept, nor told.
    def assert_left(said, message, &)
        failed = assert_raises(Sesam::Error, message, &)
        assert_equal Sesam::Error, failed.class, message
        assert_match(said, failed.message, message)
        assert_nothing_kept(message)
    end

    def assert_nothing_kept(message)
        refute_equal WRITTEN, written, "#{message}: the write was kept"
        refute_nil users.invitation(@link), "#{message}: links withdrawn"
        refute(@told.any? { it.first == :notify }, "#{message}: told")
    end

    def written = @store.first(:users, name: "alice")[:created_at]
end

# The block of confirm! returns its value: left by a halt, a redirect
# or a return, the store would keep its write and skip what the change
# does after it (the recovery links withdrawn, changed, the notice), so
# it is a Sesam::Error naming it, nothing kept. A next is a normal end;
# an exception is the application's own.
class BlockLeftTest < Minitest::Test
    include LeavingBlocks

    SAID = /the block of confirm! left by a halt or a redirect/
    LEFT = { halt: ->(way) { way.halt.call([409, {}, ["stale"]]) },
             redirect: ->(way) { way.redirect.call("/done") } }.freeze
    BODY = { current: FrontCalls::PASSWORD }.freeze

    def test_a_halt_or_a_redirect_in_the_block_is_an_error
        LEFT.each do |name, leaving|
            [:mail_changed, nil].each do |kind|
                on_leaving(confirming(kind), leaving) do |front|
                    assert_left(SAID, "#{front}, #{name}, #{kind.inspect}") do
                        post(BODY)
                    end
                end
            end
        end
    end

    def test_a_return_from_the_route_in_the_block_is_an_error
        route = lambda do |api, _env, _way|
            api.confirm!(api.body, kind: :mail_changed) do |name, store|
                store.update(:users, { created_at: WRITTEN }, name:)
                return [200, {}, ["left"]]
            end
        end
        on_fronts(route, hooks: Noting.new(@told)) do |front|
            assert_left(SAID, front.to_s) { post(BODY) }
        end
    end

    # A block left inside a rescue is told from one that raised by what
    # it raised itself, never by the error being rescued around it.
    def test_a_halt_inside_a_rescue_is_an_error
        change = lambda do |api, &block|
            raise IOError
        rescue IOError
            confirming(:mail_changed).call(api, &block)
        end
        on_leaving(change, LEFT[:halt]) do |front|
            assert_left(SAID, front.to_s) { post(BODY) }
        end
    end

    def test_a_next_in_the_block_is_a_normal_end
        on_leaving(confirming(:mail_changed), ->(_way) { next }) do |front|
            assert_equal 200, post(BODY).status, front
            assert_equal WRITTEN, written, front
            assert_nil users.invitation(@link), "#{front}: a link left open"
            assert_includes @told, %i[changed mail_changed], front.to_s
        end
    end

    def test_an_exception_in_the_block_is_raised_as_itself
        [IOError, NotImplementedError, SystemExit].each do |error|
            leaving = ->(_way) { raise error }
            on_leaving(confirming(:mail_changed), leaving) do |front|
                assert_raises(error, front.to_s) { post(BODY) }
                assert_nothing_kept("#{front}, #{error}")
            end
        end
    end

    # The same exception rescued around the change and raised in it.
    def test_an_exception_rescued_and_raised_again_is_raised_as_itself
        failed = IOError.new("again")
        change = lambda do |api, &block|
            raise failed
        rescue IOError
            confirming(:mail_changed).call(api, &block)
        end
        on_leaving(change, ->(_way) { raise failed }) do |front|
            got = assert_raises(IOError, front.to_s) { post(BODY) }
            assert_same failed, got, front.to_s
        end
    end

    # A thread killed in the block unwinds with nothing raised over it.
    def test_a_thread_dying_in_the_block_is_left_alone
        dying = ->(_way) { Thread.current.kill }
        on_leaving(confirming(:mail_changed), dying) do |front|
            thread = Thread.new { post(BODY) }
            thread.report_on_exception = false
            assert_same thread, thread.join, front
            assert_nil thread.value, front
            assert_nothing_kept(front.to_s)
        end
    end

    private

    def confirming(kind)
        lambda do |api, &block|
            api.confirm!(api.body, kind:) { |_name, store| block.call(store) }
        end
    end
end

# spend!'s block, likewise: left, the token stays open, so that a halt
# meant as a refusal does not spend it.
class SpendBlockLeftTest < Minitest::Test
    include LeavingBlocks

    SAID = /the block of spend! left by a halt or a redirect/

    def test_a_halt_or_a_redirect_in_the_block_is_an_error
        BlockLeftTest::LEFT.each do |name, leaving|
            [:mail_changed, nil].each do |kind|
                on_leaving(spending(kind), leaving) do |front|
                    message = "#{front}, #{name}, #{kind.inspect}"
                    token = token()
                    assert_left(SAID, message) { post({ token: }) }
                    assert_open(token, message)
                end
            end
        end
    end

    def test_a_next_in_the_block_is_a_normal_end
        on_leaving(spending(nil), ->(_way) { next }) do |front|
            token = token()
            assert_equal 200, post({ token: }).status, front
            assert_equal WRITTEN, written, front
            assert_equal [404, "token_closed"], said(post({ token: })), front
        end
    end

    # A block rolling back refuses the change as changed does, with a
    # kind or without: 409, the token open still.
    def test_a_rollback_in_the_block_is_a_change_refused
        [:mail_changed, nil].each do |kind|
            on_fronts(rolling_back(kind)) do |front|
                token = token()
                assert_equal [409, "change_refused"], said(post({ token: })),
                             "#{front}, #{kind.inspect}"
                assert_open(token, front)
            end
        end
    end

    private

    def spending(kind)
        lambda do |api, &block|
            api.spend!("email", api.body["token"], kind:) do |store, _token|
                block.call(store)
            end
        end
    end

    def token
        settings.tokens.issue("app.email", "alice", store: @store)
    end

    def rolling_back(kind)
        lambda do |api, _env, _way|
            api.spend!("email", api.body["token"], kind:) do |store, _token|
                store.rollback!
            end
        end
    end

    def assert_open(token, message)
        found = settings.tokens.read("app.email", token, store: @store)
        refute_nil found, "#{message}: the token was spent"
    end
end

# A hook returns its value too: `changed` left by a throw would keep a
# change whose notice is never told.
class HookLeftTest < Minitest::Test
    include LeavingBlocks

    def test_a_hook_left_by_a_throw_is_an_error
        hooks = Noting.new(@told = [], -> { throw :away })
        on_leaving(caught, ->(_way) {}, hooks:) do |front|
            assert_left(/the hook changed left by a halt or a redirect/,
                        front.to_s) do
                post(BlockLeftTest::BODY)
            end
        end
    end

    private

    def caught
        lambda do |api, &block|
            catch(:away) do
                api.confirm!(api.body, kind: :mail_changed) do |_name, store|
                    block.call(store)
                end
            end
        end
    end
end
