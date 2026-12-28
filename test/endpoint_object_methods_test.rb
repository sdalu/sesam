# frozen_string_literal: true

require "test_helper"
require "suite_policies"
require "sesam/web"

# An Endpoint keeps the hooks and the Replies it is given, those very
# objects, frozen; one whose class overrides a method of Object's
# (freeze, dup, clone, ==, respond_to?, method...) is refused, by a
# BindError naming it: sesam calls those to check and to hold what it
# is given, and one answering otherwise (a freeze returning a Hash)
# would have the Endpoint hold something else than was checked.
class EndpointObjectMethodsTest < Minitest::Test
    def test_the_given_objects_are_kept_frozen
        hooks = Class.new(Sesam::Web::Hooks).new
        replies = Class.new(Sesam::Web::Replies).new
        endpoint = Sesam::Web::Endpoint.new(settings:, hooks:, replies:)
        assert_same hooks, endpoint.hooks
        assert_same replies, endpoint.replies
        assert [hooks, replies].all?(&:frozen?), "a given object not frozen"
    end

    def test_hooks_overriding_freeze_are_refused
        hooks = overriding(Sesam::Web::Hooks, :freeze) { {} }
        error = assert_raises(Sesam::Web::BindError) do
            Sesam::Web::Endpoint.new(settings:, hooks:)
        end
        assert_match(/hooks' freeze overrides Object's/, error.message)
    end

    def test_replies_overriding_an_object_method_are_refused
        %i[freeze dup clone == respond_to? method].each do |name|
            replies = overriding(Sesam::Web::Replies, name) { self }
            error = assert_raises(Sesam::Web::BindError, name.to_s) do
                Sesam::Web::Endpoint.new(settings:, replies:)
            end
            assert_match(/replies' #{Regexp.escape(name)} overrides/,
                         error.message)
        end
    end

    def test_hooks_undefining_an_object_method_are_refused
        hooks = Class.new(Sesam::Web::Hooks) { undef_method :dup }.new
        error = assert_raises(Sesam::Web::BindError) do
            Sesam::Web::Endpoint.new(settings:, hooks:)
        end
        assert_match(/hooks' dup is undefined/, error.message)
    end

    def test_replies_undefining_an_object_method_are_refused
        replies = Class.new(Sesam::Web::Replies) { undef_method :dup }.new
        error = assert_raises(Sesam::Web::BindError) do
            Sesam::Web::Endpoint.new(settings:, replies:)
        end
        assert_match(/replies' dup is undefined/, error.message)
    end

    def test_hooks_undefining_is_a_are_refused_by_name
        hooks = Class.new(Sesam::Web::Hooks) { undef_method :is_a? }.new
        error = assert_raises(Sesam::Web::BindError) do
            Sesam::Web::Endpoint.new(settings:, hooks:)
        end
        assert_match(/hooks' is_a\? is undefined/, error.message)
    end

    def test_replies_undefining_is_a_are_refused_by_name
        replies = Class.new(Sesam::Web::Replies) { undef_method :is_a? }.new
        error = assert_raises(Sesam::Web::BindError) do
            Sesam::Web::Endpoint.new(settings:, replies:)
        end
        assert_match(/replies' is_a\? is undefined/, error.message)
    end

    private

    def settings
        store = TestStore.fresh
        given = { app: "app", lan: [], proxies: [], fresh_for: 600,
                  sign_in: %w[password],
                  session: Sesam::Session.new("s" * 40, lifetime: 3600) }
        Sesam::Settings.new(store: ->(&block) { block.call(store) },
                            **SuitePolicies.laid(given))
    end

    # An instance of a subclass of `base` whose `name` is the block.
    def overriding(base, name, &)
        Class.new(base) { define_method(name, &) }.new
    end
end
