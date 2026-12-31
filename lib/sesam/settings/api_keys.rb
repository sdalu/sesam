# frozen_string_literal: true

module Sesam
    class Settings
        # Whether a Bearer key is a way in (`api_keys`), and whether a
        # user signed in lists, makes and removes their own
        # (`own_keys`, Web::KeyRoutes): off unless given, so that
        # api_keys alone, for keys an administrator hands out, lets no
        # one make one. Part of WayChecks.
        module ApiKeys
            def api_keys? = @api_keys
            def own_keys? = @own_keys

            private

            # A key made where none is a way in would open nothing, and
            # one is made by a session alone.
            def keys!(set)
                @api_keys = one_of!(set, :api_keys, [true, false])
                @own_keys = one_of!(set, :own_keys, [true, false])
                return unless @own_keys
                raise Error, "own_keys: true, and api_keys is false" unless
                    @api_keys
                raise Error, "own_keys: true, and there is no session" unless
                    @session
            end
        end
    end
end
