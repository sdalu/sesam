# frozen_string_literal: true

require "open3"
require "rbconfig"

require "web_support"

# A hook is the application's own wherever it defines it, which
# Sesam::Web.bind tells by the method's owner: a helpers block, a
# helpers module, a private method, a superclass, a subclass, a
# classic application's top-level def; sesam's defaults are none of
# them. Each is told here by sesam_named, which bind refuses as the
# application's own while recovery is off.
class BindOwnTest < Minitest::Test
    include WebSupport

    IDLE = /recovery is off.*sesam_named/

    def test_sesam_s_defaults_are_not_the_application_s
        assert_same registered, Sesam::Web.bind(registered)
    end

    def test_a_helpers_block_s_hook_is_its_own
        registered.helpers { define_method(:sesam_named) { |_text| nil } }
        assert_idle(registered)
    end

    def test_a_helpers_module_s_hook_is_its_own
        registered.helpers(Module.new { def sesam_named(_text) = nil })
        assert_idle(registered)
    end

    def test_a_private_hook_is_its_own
        registered.helpers do
            define_method(:sesam_named) { |_text| nil }
            private :sesam_named
        end
        assert_idle(registered)
    end

    def test_a_superclass_s_hook_is_its_own
        parent = Class.new(Sinatra::Base) { def sesam_named(_text) = nil }
        assert_idle(registered(parent))
    end

    def test_a_subclass_s_hook_is_its_own
        child = Class.new(registered) { def sesam_named(_text) = nil }
        assert_idle(child)
    end

    # In a process of its own: a top-level def is a method of every
    # object's, which would be every other test's application's too.
    def test_a_classic_top_level_hook_is_its_own
        out, err, status = Open3.capture3(RbConfig.ruby, "-Ilib", "-e",
                                          CLASSIC)
        assert status.success?, err
        assert_match(IDLE, out, "the top-level def was not taken as a hook")
    end

    # The default answers over a top-level def written after the
    # registration, which bind refuses rather than leave unheard.
    def test_a_classic_hook_defined_after_registering_is_refused
        out, err, status = Open3.capture3(RbConfig.ruby, "-Ilib", "-e",
                                          late(CLASSIC))
        assert status.success?, err
        assert_match(/sesam_named.*defined after Sesam::Web was registered/,
                     out)
    end

    CLASSIC = <<~RUBY
        require "sesam/web"
        def sesam_named(_text) = nil
        Sinatra::Application.register Sesam::Web
        Sinatra::Application.set :sesam,
                                 Sesam::Settings.new(store: ->(&) {},
                                                     api_keys: true)
        begin
            Sesam::Web.bind(Sinatra::Application)
        rescue Sesam::Web::BindError => e
            puts e.message
        end
    RUBY

    private

    # CLASSIC with its top-level def moved after the registration.
    def late(script)
        def_line = "def sesam_named(_text) = nil\n"
        register = "Sinatra::Application.register Sesam::Web\n"
        assert_includes script, def_line + register
        script.sub(def_line + register, register + def_line)
    end

    def registered(parent = Sinatra::Base)
        @registered ||= begin
            sesam = settings
            Class.new(parent) do
                register Sesam::Web
                set :sesam, sesam
            end
        end
    end

    def assert_idle(app)
        failed = assert_raises(Sesam::Web::BindError) { Sesam::Web.bind(app) }
        assert_match(IDLE, failed.message, "refused for another reason")
    end
end
