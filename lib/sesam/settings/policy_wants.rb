# frozen_string_literal: true

module Sesam
    class Settings
        # What an issuer's policy wants of the other settings, refused
        # where it is not there. Part of Policies.
        module PolicyWants
            private

            # What each issuer's link or invitation stands on.
            def issuer_held!(issuer, set)
                said = if issuer == :invitation
                           nothing_set
                       else
                           recovery_held(set)
                       end
                raise Error, "#{issuer}: given, and #{said}" if said
            end

            # A link ends in a sign-in to a session, and an
            # administrator's invitation stays the way back.
            def recovery_held(set)
                return "there is no session" unless @session
                return nothing_set if nothing_set
                return "no invitation (an administrator's)" if
                    set[:invitation].nil?
                return unless passwords_asked? && @second.include?("passkey")
                "passwords are asked, second naming passkey: a link would " \
                    "set nothing for who holds one"
            end

            # Why an invitation would set nothing; nil where it does.
            def nothing_set
                return "sign_in is empty" if @sign_in.empty?
                "sign_in names passwords alone, which are asked" if
                    invited_ways.empty?
            end
        end
    end
end
