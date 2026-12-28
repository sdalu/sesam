# frozen_string_literal: true

require "sesam/web"

# What the application tells GET /session of each user, besides
# sesam's own keys: its hook, built by config.ru with the profiles.
class LanAndKeysHooks < Sesam::Web::Hooks
    def initialize(profiles)
        super()
        @profiles = profiles
    end

    def profile(_ctx, name) = @profiles.fetch(name, {})
end
