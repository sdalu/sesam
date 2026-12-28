# frozen_string_literal: true

require "open3"

require "roda_support"

# A Roda class is served by sesam once configured, and only so
# (RodaPlugin.configure): a subclass not configured, a configuration
# refused, or an r.sesam of its own is refused at load or at freeze,
# and the frozen class still serves.
class RodaConfiguredTest < Minitest::Test
    include RodaSupport

    # A subclass inherits its parent's opts, never its Endpoint: not
    # configured, it serves nothing, and refuses to freeze.
    def test_a_subclass_not_configured_is_refused
        child = Class.new(app)
        error = assert_raises(Sesam::Web::BindError) do
            call(child, "GET", "/session", peer: LAN)
        end
        assert_match(/is not configured/, error.message)
        assert_raises(Sesam::Web::BindError) { child.freeze }
        configured(child)
        assert_equal 200, call(child, "GET", "/session", peer: LAN).status
    end

    def test_a_bad_configuration_is_refused_at_load
        bare = Class.new(Roda)
        assert_raises(Sesam::Web::BindError) do
            bare.plugin Sesam::Web::RodaPlugin
        end
        assert_raises(Sesam::Web::BindError) do
            bare.plugin Sesam::Web::RodaPlugin, settings:, hooks: Object.new
        end
        assert_raises(Sesam::Web::BindError) { bare.freeze }
    end

    # Configured again and refused, a class serves no longer under the
    # Endpoint it held before.
    def test_a_class_configured_again_and_refused_serves_no_longer
        configured = app
        assert_raises(Sesam::Web::BindError) do
            configured.plugin Sesam::Web::RodaPlugin, settings: nil
        end
        assert_raises(Sesam::Web::BindError) do
            call(configured, "GET", "/session", peer: LAN)
        end
    end

    # A middleware answering GET /sub itself, never passing it on.
    class Sub
        def initialize(app) = @app = app

        def call(env)
            return @app.call(env) unless env["PATH_INFO"] == "/sub"
            [200, { "content-type" => "text/plain" }, ["sub"]]
        end
    end

    # A class whose middleware stack Roda built before a configuration
    # refused is not served by that stack, which no gate fronts.
    def test_a_stack_built_before_a_refused_configuration_serves_nothing
        bare = Class.new(Roda)
        bare.use Sub
        bare.app
        assert_raises(Sesam::Web::BindError) do
            bare.plugin Sesam::Web::RodaPlugin, settings: nil
        end
        assert_raises(Sesam::Web::BindError) { call(bare, "GET", "/sub") }
    end

    # Configured again with a keyword it does not take, a class serves
    # no longer under the Endpoint it held before either.
    def test_a_class_configured_again_with_a_bad_keyword_serves_no_longer
        configured = app
        assert_raises(ArgumentError) do
            configured.plugin Sesam::Web::RodaPlugin, settings:, setings: 1
        end
        assert_raises(Sesam::Web::BindError) do
            call(configured, "GET", "/session", peer: LAN)
        end
    end

    # Roda serves a class loading plugin :middleware through a
    # subclass of its own, never configured: refused when loaded,
    # before sesam's plugin (at configure) or after it, since a Rack
    # `use` of the class, not frozen, builds that subclass with no
    # freeze nor rack app of the class's to refuse it; the class
    # refuses to freeze still.
    def test_plugin_middleware_is_refused_at_load
        before = Class.new(Roda) { plugin :middleware }
        error = assert_raises(Sesam::Web::BindError) { configured(before) }
        assert_match(/plugin :middleware/, error.message)
        after = app
        error = assert_raises(Sesam::Web::BindError) do
            after.plugin :middleware
        end
        assert_match(/plugin :middleware/, error.message)
        assert_raises(Sesam::Web::BindError) { after.freeze }
    end

    def test_a_sesam_of_the_application_s_own_is_refused
        own = Class.new(Roda)
        own::RodaRequest.define_method(:sesam) { :own }
        assert_raises(Sesam::Web::BindError) { configured(own) }
    end

    def test_the_frozen_application_still_serves
        frozen = app.freeze
        assert_predicate frozen, :frozen?
        assert_equal 200, call(frozen, "GET", "/session", peer: LAN).status
        assert_equal [401, "sign_in_required"],
                     said(call(frozen, "GET", "/secret"))
        got = call(frozen, "GET", "/secret", "HTTP_COOKIE" => signed_in(frozen))
        assert_equal [200, "alice"], [got.status, data(got)["user"]]
    end

    # Roda, written ::Roda inside sesam, is Roda's own: none of sesam's.
    def test_roda_inside_sesam_is_roda_s_own
        assert_equal ::Roda, Sesam::Web.const_get(:Roda)
        refute Sesam.const_defined?(:Roda, false)
        refute Sesam::Web.const_defined?(:Roda, false)
    end

    def test_without_roda_the_require_says_so
        hide = <<~RUBY
            module Kernel
                alias_method :was, :require
                def require(n) = n == "roda" ? raise(LoadError, n) : was(n)
            end
            require "sesam/web/roda_plugin"
        RUBY
        _, err, = Open3.capture3(RbConfig.ruby, "-Ilib", "-e", hide)
        assert_match(/needs the roda gem/, err)
    end

    def test_the_shared_layer_loads_no_roda
        script = 'require "sesam/web"; print defined?(::Roda).inspect'
        out, err, status = Open3.capture3(RbConfig.ruby, "-Ilib", "-e", script)
        assert status.success?, err
        assert_equal "nil", out, "sesam/web loaded Roda"
    end
end
