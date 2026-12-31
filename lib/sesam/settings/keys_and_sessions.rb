# frozen_string_literal: true

module Sesam
    class Settings
        # What a caller is known by besides a proof, and what of it is a
        # user's own to see and end: whether a Bearer key is a way in
        # (`api_keys`); whether a user signed in lists, makes and removes
        # their own (`own_keys`, Web::KeyRoutes), off unless given, so
        # that api_keys alone, for keys an administrator hands out, lets
        # no one make one; whether their sessions are kept in the store,
        # one row each, for them to list and end one alone
        # (`own_sessions`, Users::Sessions, Web::SessionListRoutes), off
        # unless given, a session then being its cookie and nothing else.
        # own_sessions turned on or off signs everyone out once: a cookie
        # without a row, or with one nobody reads, is no session
        # (Credential). Part of WayChecks.
        module KeysAndSessions
            def api_keys? = @api_keys
            def own_keys? = @own_keys
            def own_sessions? = @own_sessions

            private

            # A key made where none is a way in would open nothing, one is
            # made by a session alone, and with none there is no list.
            def keys_and_sessions!(set)
                @api_keys, @own_keys, @own_sessions =
                    %i[api_keys own_keys own_sessions]
                    .map { one_of!(set, it, [true, false]) }
                if @own_keys && !@api_keys
                    raise Error, "own_keys: true, and api_keys is false"
                end
                own = { own_keys: @own_keys,
                        own_sessions: @own_sessions }.key(true)
                return if own.nil? || @session
                raise Error, "#{own}: true, and there is no session"
            end
        end
    end
end
