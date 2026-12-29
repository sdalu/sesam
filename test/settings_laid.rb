# frozen_string_literal: true

require "test_helper"
require "suite_policies"

# Settings with the suite's policies laid on what a test gives, and keys
# signing in; no proxies, where a session wants them said.
module SettingsLaid
    STORE = ->(&block) { block.call(TestStore.fresh) }

    def settings(**)
        given = SuitePolicies.laid({ api_keys: true, ** })
        given = { proxies: [], **given } if given[:session]
        Sesam::Settings.new(store: STORE, **given)
    end
end
