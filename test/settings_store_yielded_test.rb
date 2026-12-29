# frozen_string_literal: true

require "rack_support"

# A `store:` given as a callable yields its store to the block it is
# given. One that answers its store instead runs nothing: a Sesam::Error
# at each use, where a count left at 0 or a sign-in refused would say
# something false. What a use gives back is its block's value, whatever
# the callable returns.
class SettingsStoreYieldedTest < Minitest::Test
    include RackSupport

    def made(store) = Sesam::Settings.new(store:, api_keys: true)

    def test_a_callable_yielding_no_store_is_an_error_at_each_use
        settings = made(-> { @store })
        2.times do
            error = assert_raises(Sesam::Error) { settings.store { 1 } }
            assert_match(/\Astore: .*yield/, error.message)
            assert_raises(Sesam::Error) { settings.with_users(&:names) }
        end
    end

    # The callable's own value, true after a log line say, is not the
    # block's.
    def test_a_use_gives_the_block_s_value
        settings = made(lambda do |&block|
            block.call(@store)
            :the_callable_s
        end)
        assert_equal(:the_block_s, settings.store { :the_block_s })
        assert_nil(settings.store { nil })
        assert_equal(%w[alice], settings.with_users { it.list.map(&:name) })
    end

    # A block left early leaves the callable too, whose ensure runs.
    def test_a_block_left_early_is_no_error
        closed = 0
        settings = made(lambda do |&block|
            block.call(@store)
        ensure
            closed += 1
        end)
        assert_equal(:left, settings.store { break :left })
        catch(:out) { settings.store { throw :out } }
        assert_equal 2, closed
    end

    # Through the web layer: the error is a sign-in's own, no refusal.
    def test_a_sign_in_raises_it
        @app = built(signing_in(-> { @store }), downstream)
        assert_raises(Sesam::Error) do
            call("POST", "/session/password",
                 { name: "alice", password: PASSWORD })
        end
    end

    private

    def signing_in(store)
        Sesam::Settings.new(
            store:, sign_in: %w[password], proxies: [],
            session: Sesam::Session.new("s" * 40, lifetime: 3600),
            fresh_for: 600, invitation: { sessions: :end }
        )
    end
end
