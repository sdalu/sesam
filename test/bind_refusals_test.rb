# frozen_string_literal: true

require "web_support"

# What Sesam::Web.bind refuses, each by a BindError naming it, at boot:
# what is not a registered application, a renderer sesam would not
# call, a hook misspelt or unable to take sesam's call, and a hook the
# settings need left at its default or one they would never call. A
# setting that is no Settings is refused in sign_out_and_unset_test.rb,
# a clash defined after registering in web_api_test.rb.
class BindRefusalsTest < Minitest::Test
    include WebSupport

    def test_an_instance_is_refused
        assert_refused(/Sinatra::Base subclass/) { Sesam::Web.bind(built.new) }
    end

    def test_a_module_is_refused
        held = Module.new { include Sesam::Web::Api }
        assert_refused(/Sinatra::Base subclass/) { Sesam::Web.bind(held) }
    end

    def test_an_application_not_registering_sesam_is_refused
        plain = Class.new(Sinatra::Base)
        assert_refused(/register Sesam::Web/) { Sesam::Web.bind(plain) }
    end

    def test_a_renderer_of_another_name_is_refused
        built.set(:sesam_replies, Module.new { def rendered(_) = nil })
        assert_refused(/sesam_replies.*rendered/) { Sesam::Web.bind(built) }
    end

    # A renderer is checked by what it takes, never called: an answer
    # taking no argument would raise at the first answer instead.
    def test_a_renderer_unable_to_take_what_it_renders_is_refused
        built.set(:sesam_replies, Module.new { def answer = nil })
        assert_refused(/sesam_replies.*answer/) { Sesam::Web.bind(built) }
        built.set(:sesam_replies, Module.new { def refusal(_, _) = nil })
        assert_refused(/sesam_replies.*refusal/) { Sesam::Web.bind(built) }
    end

    # What a render finds is checked, an included module's methods
    # too: an answer it inherits unable to take its one argument would
    # raise at the first answer, and one of another name is never
    # called.
    def test_a_renderer_s_inherited_methods_are_checked
        inherited = Module.new { def answer(_, _) = nil }
        built.set(:sesam_replies, Module.new { include inherited })
        assert_refused(/sesam_replies.*answer/) { Sesam::Web.bind(built) }
        inherited = Module.new { def rendered(_) = nil }
        built.set(:sesam_replies, Module.new { include inherited })
        assert_refused(/sesam_replies.*rendered/) { Sesam::Web.bind(built) }
    end

    # A Class is a Module too, but is not included as a renderer is.
    def test_a_class_as_renderer_is_refused
        built.set(:sesam_replies, Class.new { def answer(data) = data })
        assert_refused(/sesam_replies is a Module/) { Sesam::Web.bind(built) }
    end

    def test_a_misspelt_hook_is_refused
        built.define_method(:sesam_send_invite) { |_name, _token| true }
        assert_refused(/sesam_send_invite is no hook/) { Sesam::Web.bind(built) }
    end

    def test_a_hook_taking_too_few_arguments_is_refused
        built.define_method(:sesam_profile) { {} }
        assert_refused(/sesam_profile cannot take/) { Sesam::Web.bind(built) }
    end

    def test_a_hook_taking_too_many_arguments_is_refused
        built.define_method(:sesam_changed) { |_change, _store, _more| nil }
        assert_refused(/sesam_changed cannot take/) { Sesam::Web.bind(built) }
    end

    def test_a_hook_asking_a_keyword_is_refused
        built.define_method(:sesam_notify) { |_name, _kind, said:| said }
        assert_refused(/sesam_notify cannot take/) { Sesam::Web.bind(built) }
    end

    def test_recovery_without_its_hooks_is_refused
        @built = bare(recovery: {})
        built.define_method(:sesam_reachable?) { |_name| true }
        assert_refused(/recovery is on.*no sesam_send_invitation/) do
            Sesam::Web.bind(built)
        end
    end

    def test_a_code_without_its_sender_is_refused
        @built = bare(confirm_only: %w[code])
        assert_refused(/names code.*no sesam_send_code/) do
            Sesam::Web.bind(built)
        end
    end

    def test_a_second_code_without_its_asker_is_refused
        @built = bare(second: %w[code])
        built.define_method(:sesam_send_code) { |*| true }
        assert_refused(/second names code.*no sesam_second_by/) do
            Sesam::Web.bind(built)
        end
    end

    def test_a_recovery_hook_without_recovery_is_refused
        built.define_method(:sesam_named) { |_text| nil }
        assert_refused(/recovery is off.*sesam_named/) { Sesam::Web.bind(built) }
    end

    def test_a_sender_with_no_code_listed_is_refused
        built.define_method(:sesam_send_code) { |*| true }
        assert_refused(/no list names code.*sesam_send_code/) do
            Sesam::Web.bind(built)
        end
    end

    def test_a_second_asker_with_no_second_is_refused
        built.define_method(:sesam_second_by) { |*| [] }
        assert_refused(/second is empty.*sesam_second_by/) do
            Sesam::Web.bind(built)
        end
    end

    def test_a_hook_removed_outright_is_refused
        built.send(:undef_method, :sesam_profile)
        assert_refused(/sesam_profile/) { Sesam::Web.bind(built) }
    end

    private

    # An application registering sesam and defining nothing else,
    # unbound: bind is what these tests call.
    def built = @built ||= bare

    def bare(**given)
        sesam = settings(**given)
        Class.new(Sinatra::Base) do
            register Sesam::Web
            set :sesam, sesam
        end
    end

    def assert_refused(said, &)
        failed = assert_raises(Sesam::Web::BindError, &)
        assert_match(said, failed.message, "refused for another reason")
    end
end
