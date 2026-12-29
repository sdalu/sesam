# frozen_string_literal: true

module Sesam
    class Settings
        # Whether a password sign-in takes, besides a login, what the
        # application knows a user by (its hook `named`: an email
        # address): off unless given, since the hook is then asked in
        # every sign-in, and decides whose password is checked. Part of
        # WayChecks.
        module SignInNamed
            def sign_in_named? = @sign_in_named

            private

            # An address is typed beside a password alone: a passkey signs
            # in with no name.
            def sign_in_named!(set)
                @sign_in_named = one_of!(set, :sign_in_named, [true, false])
                return if !@sign_in_named || @sign_in.include?("password")
                raise Error, "sign_in_named: true, and sign_in names no " \
                             "password"
            end
        end
    end
end
