# frozen_string_literal: true

require "test_helper"
require "suite_policies"

# Settings with the suite's policies laid on what a test gives, and keys
# signing in.
module SettingsLaid
    STORE = ->(&block) { block.call(TestStore.fresh) }

    def settings(**)
        given = SuitePolicies.laid({ api_keys: true, ** })
        Sesam::Settings.new(store: STORE, **given)
    end
end
