# frozen_string_literal: true

module Sesam
    module Web
        # What a hook and a renderer are handed first (Hooks, Replies):
        # the request it runs for, read only, never state of the hooks
        # object's own, which every request shares. `request` is its
        # Rack request (::Rack::Request: where it came from and how;
        # for a hook the outbox runs, the KEPT env alone, Detached),
        # `settings` the Endpoint's Settings, and `api` the request's
        # Api.
        Context = Data.define(:request, :settings, :api)
    end
end
