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

            # The identity (#identity_of) of the user the body
            # names, the password it gives theirs, or 403, counted by the
            # text typed; its failures, and their name's, forgotten once
            # it matches.
            def password_checked!
                text = typed
                given = sesam_request.body["password"]
                identity = limits.sign_in_counted(text) do
                    identity_of(text, given)
                end
                sesam_request.refuse(403, :sign_in_refused) unless identity
                [text, identity.name].each { limits.tries_forgotten!(it) }
                identity
            end

            private

            # The identity of the user `text` names, `password` theirs:
            # kept here, or asked of who keeps it.
            def identity_of(text, password)
                name = user(text)
                return asked(text, name, password) if sesam.passwords_asked?
                with_users { it.password_identity(name, password) }
            end

            # The same, the password asked (PasswordProof#right?): for a
            # text that names nobody too (#nobody), so that the time taken
            # does not say who has an account. A user is let in as read
            # before the hook, so that sessions ended meanwhile end this
            # one too, and read again after it: one locked or removed
            # meanwhile is not let in, and one the hook added is found.
            def asked(text, name, password)
                known = kept(name)
                before = elsewhere(known)
                asked = known || nobody(text) or return
                return unless part(SessionRoutes).right?(asked, password)
                after = elsewhere(known || user(text))
                known ? after && before : after
            end

            # The identity of `name`, their password kept elsewhere.
            def elsewhere(name) = with_users { it.password_elsewhere(name) }

            # `text` where it could be a user's name, or an address, and is
            # nobody's; nil for what no user could be, or a reserved name.
            def nobody(text)
                Users.name!(text, reserved: sesam.reserved)
            rescue Users::Error => e
                return if e.said.code == :user_name_reserved
                text if sesam.sign_in_named? && SignInName.shaped?(text)
            end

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
