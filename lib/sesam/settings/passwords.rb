# frozen_string_literal: true

module Sesam
    class Settings
        # Whose the passwords are: sesam's, kept in its store (:kept), or
        # another's, a directory's say (:asked), which the hook
        # check_password asks at each sign-in and confirmation. Then
        # none kept in the store is read, and none is set by any route.
        # Part of WayChecks.
        module Passwords
            def passwords_asked? = @passwords == :asked

            # The kinds an invitation sets (Web::InviteRoutes): those
            # signing in, but a password kept elsewhere.
            def invited_ways
                passwords_asked? ? @sign_in - ["password"] : @sign_in
            end

            # Whether `name` has a password, as `users` (Users) keep them;
            # everyone where they are another's, who alone could say.
            def password?(name, users)
                passwords_asked? || users.password?(name)
            end

            private

            def passwords!(set)
                @passwords = one_of!(set, :passwords, %i[kept asked])
                return if !passwords_asked? || @sign_in.include?("password")
                raise Error, "passwords: asked, and sign_in names no password"
            end
        end
    end
end
