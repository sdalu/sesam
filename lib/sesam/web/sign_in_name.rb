# frozen_string_literal: true

module Sesam
    module Web
        # Whom the text typed at a password sign-in names: a login, or
        # with sign_in_named, what the application knows a user by (its
        # hook `named`: an email address), the login first. The hook is
        # asked for a login too, and the users table read as often
        # whoever is found, so that the time taken does not say who has
        # an account; what the hook takes is its own to keep even
        # (docs/hooks.md). Nothing here is counted: a try is, by the text
        # typed, before anyone is looked up (ThrottleKeys#try_key).
        class SignInName < Part
            # The longest text that may name anyone: an address's own
            # limit (RFC 5321's path, less its brackets).
            LONGEST = 254

            # Whether `text` may name anyone: an empty one would find
            # the user an application has no address of.
            def self.shaped?(text) = !text.empty? && text.length <= LONGEST

            # The identity (Users#password_identity) of the user the body
            # names, the password it gives theirs, or 403, counted by the
            # text typed; its failures, and their name's, forgotten once
            # it matches.
            def password_checked!
                text = typed
                given = sesam_request.body["password"]
                identity = limits.sign_in_counted(text) do
                    name = user(text)
                    with_users { it.password_identity(name, given) }
                end
                sesam_request.refuse(403, :sign_in_refused) unless identity
                [text, identity.name].each { limits.tries_forgotten!(it) }
                identity
            end

            private

            # The text the body gives, the spaces around it dropped where
            # an address may be typed; "", nobody's, for what is no text
            # there. Frozen: the hook is handed what the try is counted
            # by.
            def typed
                name = sesam_request.body["name"]
                return name.to_s unless sesam.sign_in_named?
                name.is_a?(String) ? name.strip.freeze : ""
            end

            # The name of the user `text` names, as kept; "" for nobody.
            def user(text)
                return text unless sesam.sign_in_named?
                return "" unless SignInName.shaped?(text)
                login = kept(text)
                told = kept(hook(:named, text))
                login || told || ""
            end

            def kept(name) = with_users { it.name_sought(name) }
        end
    end
end
