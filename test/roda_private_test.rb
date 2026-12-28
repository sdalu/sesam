# frozen_string_literal: true

require "roda_support"
require "roda/plugins/error_handler"

# RodaPlugin reaches into Roda past its public API: Gated wraps
# error_handler's private _handle_error (a Refused raised after the
# tree answered as sesam's refusal, any other handled by it, an
# application's own override of it included), Handled.answer
# extending the instance with Watched, which wraps the private
# _roda_after error_handler's handling calls (an after hook's Refused
# on its answer answered as sesam's), and its _roda_handle_main_route
# (sesam's answer whole past the after hooks), wraps
# _roda_run_main_route (the gate), RodaPlugin.dispatched! calls
# the private class method use_new_dispatch_api? (an instance call
# dispatched around the gate refused), and ClassMethods replaces the
# private build_rack_app, building the middleware stack as it does
# around base_rack_app_callable; RodaPlugin.configure forgets the
# rack app Roda caches in @app (RodaConfiguredTest holds it). Each is
# read against this
# Roda, which this test pins: a Roda that renames one, or changes
# what it takes, would leave a request ungated or a refusal not
# sesam's without failing another test, so moving Roda means reading
# them again.
class RodaPrivateTest < Minitest::Test
    def test_the_overrides_are_read_against_this_roda
        assert_match(/\A3\.111\./, Roda::RodaVersion,
                     "Roda moved: read RodaPlugin's overrides again")
        handling = Roda::RodaPlugins::ErrorHandler::InstanceMethods
        assert_private handling, :_handle_error, [%i[req e]]
        assert_public handling, :_roda_handle_main_route, []
        base = Roda::RodaPlugins::Base
        assert_public base::InstanceMethods, :_roda_run_main_route,
                      [%i[req r]]
        assert_public base::InstanceMethods, :_roda_handle_main_route, []
        assert_private base::ClassMethods, :use_new_dispatch_api?, []
    end

    # The after hooks Watched wraps while error_handler handles an
    # exception.
    def test_the_after_hooks_watched_are_read_against_this_roda
        assert_match(/\A3\.111\./, Roda::RodaVersion)
        handling = Roda::RodaPlugins::ErrorHandler::InstanceMethods
        assert_private handling, :_roda_after, [%i[req res]]
    end

    def test_the_rack_app_s_build_is_read_against_this_roda
        assert_match(/\A3\.111\./, Roda::RodaVersion)
        base = Roda::RodaPlugins::Base::ClassMethods
        assert_private base, :build_rack_app, []
        assert_private base, :base_rack_app_callable, [%i[opt new_api]]
    end

    private

    # `name` a private instance method of `owner` taking `parameters`.
    def assert_private(owner, name, parameters)
        assert_includes owner.private_instance_methods(false), name
        assert_equal parameters, owner.instance_method(name).parameters
    end

    # `name` a public instance method of `owner` taking `parameters`.
    def assert_public(owner, name, parameters)
        assert_includes owner.public_instance_methods(false), name
        assert_equal parameters, owner.instance_method(name).parameters
    end
end
