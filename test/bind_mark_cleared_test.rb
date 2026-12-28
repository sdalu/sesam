# frozen_string_literal: true

require "web_support"

# Binding again takes the Endpoint away before it checks: an application
# that fails its checks then (a hook its settings need removed) serves
# nothing of sesam's, rather than going on under the Endpoint it earned
# before.
class BindMarkClearedTest < Minitest::Test
    include WebSupport

    def test_a_failed_rebind_leaves_the_application_unbound
        @given = { recovery: {} }
        hooks.superclass.remove_method(:send_invitation)
        assert_raises(Sesam::Web::BindError) { WebSupport.bind(app) }
        failed = assert_raises(Sesam::Web::BindError) do
            get("https://#{HOST}/session", nil, from(LAN))
        end
        assert_match(/not bound/, failed.message, "refused for another reason")
    end
end
