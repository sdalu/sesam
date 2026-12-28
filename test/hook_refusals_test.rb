# frozen_string_literal: true

require "web_support"

# What an Endpoint refuses of the hooks, each by a BindError naming it,
# at boot: a hook misspelt, hidden or unable to take sesam's call, and
# a hook the settings need left at its default or one they would never
# call.
class HookRefusalsTest < Minitest::Test
    include WebSupport

    def test_a_misspelt_hook_is_refused
        hooks.define_method(:send_invite) { |_ctx, _name, _token| true }
        assert_refused(/send_invite is no hook/) { endpoint }
    end

    # A hook made private would fail the request calling it.
    def test_a_hook_hidden_is_refused
        hooks.send(:private, :profile)
        assert_refused(/hooks' profile is not public/) { endpoint }
    end

    def test_a_hook_taking_too_few_arguments_is_refused
        hooks.define_method(:profile) { |_ctx| {} }
        assert_refused(/profile cannot take/) { endpoint }
    end

    def test_a_hook_taking_too_many_arguments_is_refused
        hooks.define_method(:changed) { |_ctx, _change, _store, _more| nil }
        assert_refused(/changed cannot take/) { endpoint }
    end

    def test_a_hook_asking_a_keyword_is_refused
        hooks.define_method(:notify) { |_ctx, _name, _kind, said:| said }
        assert_refused(/notify cannot take/) { endpoint }
    end

    # What a route tells (Api#tell) reaches notify as keywords: one
    # taking none would fail on a worker, after the change was kept.
    def test_a_notify_taking_no_keywords_is_refused
        hooks.define_method(:notify) { |_ctx, _name, _kind| nil }
        assert_refused(/notify cannot take/) { endpoint }
    end

    def test_recovery_without_its_hooks_is_refused
        @given = { recovery: {} }
        hooks.define_method(:reachable?) { |_ctx, _name| true }
        hooks.superclass.send(:remove_method, :send_invitation)
        assert_refused(/recovery is on.*no send_invitation/) { endpoint }
    end

    def test_a_code_without_its_sender_is_refused
        @given = { confirm_only: %w[code] }
        hooks.superclass.send(:remove_method, :send_code)
        assert_refused(/names code.*no send_code/) { endpoint }
    end

    def test_a_second_code_without_its_asker_is_refused
        @given = { second: %w[code] }
        hooks.define_method(:send_code) { |*| true }
        hooks.superclass.send(:remove_method, :second_by)
        assert_refused(/second names code.*no second_by/) { endpoint }
    end

    def test_a_recovery_hook_without_recovery_is_refused
        hooks.define_method(:named) { |_ctx, _text| nil }
        assert_refused(/recovery is off.*named/) { endpoint }
    end

    def test_a_sender_with_no_code_listed_is_refused
        hooks.define_method(:send_code) { |*| true }
        assert_refused(/no list names code.*send_code/) { endpoint }
    end

    def test_a_second_asker_with_no_second_is_refused
        hooks.define_method(:second_by) { |*| [] }
        assert_refused(/second is empty.*second_by/) { endpoint }
    end

    def test_a_hook_removed_outright_is_refused
        hooks.send(:undef_method, :profile)
        assert_refused(/profile/) { endpoint }
    end

    private

    # An Endpoint of the test's Settings, hooks and renderer, as
    # WebSupport.bind makes one, each replaceable.
    def endpoint(hooks: app.test_hooks.new, replies: Sesam::Web::Replies.new)
        Sesam::Web::Endpoint.new(settings: app.test_settings, hooks:, replies:)
    end

    def assert_refused(said, &)
        failed = assert_raises(Sesam::Web::BindError, &)
        assert_match(said, failed.message, "refused for another reason")
    end
end
