# frozen_string_literal: true

require "web_support"

# What an Endpoint refuses to be made of, and what
# SinatraExtension.bind refuses of the class, each by a BindError naming
# it, at boot: what is not a registered application, a class whose
# helper sesam is shadowed or which keeps a sesam_* method, hooks or a
# renderer of another class, and a renderer sesam would not call. The
# hooks' own refusals are hook_refusals_test.rb's; a setting that is
# no Settings is refused in sign_out_and_unset_test.rb.
class BindRefusalsTest < Minitest::Test
    include WebSupport

    def test_an_instance_is_refused
        assert_refused(/Sinatra::Base subclass/) { bind(bare.new) }
    end

    def test_a_module_is_refused
        assert_refused(/Sinatra::Base subclass/) { bind(Module.new) }
    end

    def test_an_application_not_registering_sesam_is_refused
        plain = Class.new(Sinatra::Base)
        assert_refused(/register Sesam::Web::SinatraExtension/) do
            bind(plain)
        end
    end

    # The application reaches its Api by `sesam` alone: a helper of its
    # own by that name would answer instead.
    def test_a_helper_shadowing_sesam_is_refused
        built = bare
        built.helpers(Module.new { def sesam = :mine })
        assert_refused(/defines its own sesam/) { bind(built) }
    end

    # A sesam_* method is a helper of no sesam's, or a hook written as
    # the application's own method, which sesam would never call.
    def test_a_sesam_method_of_the_application_s_is_refused
        built = bare
        built.helpers(Module.new { def sesam_named(_text) = nil })
        assert_refused(/sesam_named: no method of the application/) do
            bind(built)
        end
    end

    def test_hooks_of_another_class_are_refused
        assert_refused(/hooks: is a Sesam::Web::Hooks/) do
            endpoint(hooks: Object.new)
        end
    end

    def test_replies_of_another_class_are_refused
        assert_refused(/replies: is a Sesam::Web::Replies, not a Module/) do
            endpoint(replies: Module.new { def answer(_, data) = data })
        end
    end

    def test_a_renderer_of_another_name_is_refused
        replies = Class.new(Sesam::Web::Replies) { def rendered(_) = nil }
        assert_refused(/rendered is no renderer/) do
            endpoint(replies: replies.new)
        end
    end

    # A renderer is checked by what it takes, never called: an answer
    # taking one argument would raise at the first answer instead.
    def test_a_renderer_unable_to_take_what_it_renders_is_refused
        replies = Class.new(Sesam::Web::Replies) { def answer(_) = nil }
        assert_refused(/replies' answer cannot take/) do
            endpoint(replies: replies.new)
        end
        replies = Class.new(Sesam::Web::Replies) { def refusal(_, _, _) = nil }
        assert_refused(/replies' refusal cannot take/) do
            endpoint(replies: replies.new)
        end
    end

    # What a render finds is checked, an included module's methods
    # too: an answer it inherits unable to take its two arguments would
    # raise at the first answer, and one of another name is never
    # called.
    def test_a_renderer_s_inherited_methods_are_checked
        inherited = Module.new { def answer(_) = nil }
        replies = Class.new(Sesam::Web::Replies) { include inherited }
        assert_refused(/replies' answer/) { endpoint(replies: replies.new) }
        inherited = Module.new { def rendered(_) = nil }
        replies = Class.new(Sesam::Web::Replies) { include inherited }
        assert_refused(/rendered is no renderer/) do
            endpoint(replies: replies.new)
        end
    end

    private

    # An Endpoint of the test's Settings, hooks and renderer, as
    # WebSupport.bind makes one, each replaceable.
    def endpoint(hooks: app.test_hooks.new, replies: Sesam::Web::Replies.new)
        Sesam::Web::Endpoint.new(settings: app.test_settings, hooks:, replies:)
    end

    def bind(klass) = Sesam::Web::SinatraExtension.bind(klass, settings:)

    # An application registering sesam and defining nothing else,
    # unbound: bind is what these tests call.
    def bare
        Class.new(Sinatra::Base) { register Sesam::Web::SinatraExtension }
    end

    def assert_refused(said, &)
        failed = assert_raises(Sesam::Web::BindError, &)
        assert_match(said, failed.message, "refused for another reason")
    end
end
