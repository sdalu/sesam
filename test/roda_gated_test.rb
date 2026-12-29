# frozen_string_literal: true

require "roda_support"

# No request reaches a Roda class's own code around sesam's gate
# (RodaPlugin::Gated): an instance call of its own, which Roda
# dispatches by its old API, never through the gate, is refused; a
# class whose configuration was refused, or a subclass never
# configured, fails closed on every request, before any plugin of its
# own runs.
class RodaGatedTest < Minitest::Test
    include RodaSupport

    # An instance call, as an application or a plugin of its defines it.
    CALLING = Module.new { define_method(:call) { |&b| super(&b) } }

    def test_an_instance_call_of_the_class_s_is_refused_at_configure
        own = Class.new(Roda) { define_method(:call) { |&b| super(&b) } }
        capture_io do
            assert_raises(Sesam::Web::BindError) { configured(own) }
        end
    end

    def test_an_instance_call_defined_later_is_refused_when_built
        later = app
        later.define_method(:call) { |&b| super(&b) }
        capture_io do
            assert_raises(Sesam::Web::BindError) { later.freeze }
            assert_raises(Sesam::Web::BindError) do
                call(later, "GET", "/api", peer: LAN)
            end
        end
        assert_empty @ran, "the tree ran outside the gate"
    end

    def test_an_instance_call_of_a_plugin_s_is_refused_when_built
        own = Module.new
        own.const_set(:InstanceMethods, CALLING)
        later = app { plugin own }
        capture_io do
            assert_raises(Sesam::Web::BindError) do
                call(later, "GET", "/api", peer: LAN)
            end
        end
    end

    # A class whose first configuration was refused, its rack app built
    # before, serves its tree to no one.
    def test_a_class_refused_at_its_first_configure_fails_closed
        refused = Class.new(Roda)
        refused.route { |_| "open" }
        refused.app
        assert_raises(Sesam::Web::BindError) do
            refused.plugin Sesam::Web::RodaPlugin, settings: nil
        end
        assert_raises(Sesam::Web::BindError) { call(refused, "GET", "/") }
    end

    # A subclass never configured runs none of its own plugins' code: a
    # before hook that would answer 200 never runs.
    def test_a_subclass_not_configured_runs_no_hook_of_its_own
        child = halting(Class.new(app))
        asked = [["/session", LAN], ["/secret", WAN], ["/api", LAN]]
        asked.each do |path, peer|
            assert_raises(Sesam::Web::BindError) do
                call(child, "GET", path, peer:)
            end
        end
        assert_empty @ran, "the subclass's hook or tree ran"
    end

    # So does one its class's direct_call dispatches past its rack app
    # (plugin :direct_call), which alone is checked as it is built.
    def test_a_subclass_not_configured_called_directly_runs_no_hook
        child = halting(Class.new(app { plugin :direct_call }))
        [["/session", LAN], ["/secret", WAN]].each do |path, peer|
            error = assert_raises(Sesam::Web::BindError) do
                call(child, "GET", path, peer:)
            end
            assert_match(/is not configured/, error.message)
        end
        assert_empty @ran, "the subclass's hook or tree ran"
    end

    # Configured, it is served by direct_call as by its rack app.
    def test_a_subclass_configured_is_served_directly
        child = configured(Class.new(app { plugin :direct_call }))
        assert_equal [401, "sign_in_required"],
                     said(call(child, "GET", "/secret"))
        assert_equal 200, call(child, "GET", "/api", peer: LAN).status
    end

    private

    # `klass` with a before hook of its own answering 200.
    def halting(klass)
        ran = @ran
        klass.plugin :hooks
        klass.before do
            ran << :before
            request.halt [200, {}, ["before"]]
        end
        klass
    end
end
