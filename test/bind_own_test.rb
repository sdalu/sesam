# frozen_string_literal: true

require "web_support"

# A hook is the application's own wherever its hooks object finds it
# below Sesam::Web::Hooks, which the Endpoint tells by the method's
# owner: its class, a module the class includes, a class between it and
# Hooks, the object's own singleton; sesam's defaults, Hooks' methods,
# are none of them. Each is told here by named, which the Endpoint
# refuses as the application's own while recovery is off.
class BindOwnTest < Minitest::Test
    include WebSupport

    IDLE = /recovery is off.*named/

    def test_sesam_s_defaults_are_not_the_application_s
        endpoint = Sesam::Web::Endpoint.new(settings:,
                                            hooks: Sesam::Web::Hooks.new)
        refute(Sesam::Web::Hooks::NAMES.any? { endpoint.own?(it) },
               "a default taken for the application's own")
    end

    def test_a_subclass_s_hook_is_its_own
        assert_idle(Class.new(Sesam::Web::Hooks) { def named(_, _) = nil }.new)
    end

    def test_an_included_module_s_hook_is_its_own
        own = Module.new { def named(_, _) = nil }
        assert_idle(Class.new(Sesam::Web::Hooks) { include own }.new)
    end

    def test_a_parent_s_hook_is_its_own
        parent = Class.new(Sesam::Web::Hooks) { def named(_, _) = nil }
        assert_idle(Class.new(parent).new)
    end

    def test_a_singleton_s_hook_is_its_own
        hooks = Sesam::Web::Hooks.new
        def hooks.named(_, _) = nil
        assert_idle(hooks)
    end

    private

    def assert_idle(hooks)
        failed = assert_raises(Sesam::Web::BindError) do
            Sesam::Web::Endpoint.new(settings:, hooks:)
        end
        assert_match(IDLE, failed.message, "refused for another reason")
    end
end
