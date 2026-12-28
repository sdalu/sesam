# frozen_string_literal: true

require "web_support"

# Binding again takes the mark away before it checks: an application
# that fails its checks then (a hook its settings need removed) serves
# nothing of sesam's, rather than going on under the mark it earned
# before.
class BindMarkClearedTest < Minitest::Test
    include WebSupport

    def test_a_failed_rebind_leaves_the_application_unbound
        @given = { recovery: {} }
        Sesam::Web.bind(app)
        hooks = app.instance_method(:sesam_send_invitation).owner
        hooks.remove_method(:sesam_send_invitation)
        assert_raises(Sesam::Web::BindError) { Sesam::Web.bind(app) }
        failed = assert_raises(Sesam::Web::BindError) do
            get("https://#{HOST}/session", nil, from(LAN))
        end
        assert_match(/not bound/, failed.message, "refused for another reason")
    end
end
