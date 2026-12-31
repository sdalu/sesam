# frozen_string_literal: true

module Sesam
    # What sesam says to a person, by code: the English for each, its
    # values named (%{name}) and given beside it, so that an application
    # speaking another language translates by code, places the values
    # where its own words want them, and never matches on the English.
    # Every code sesam says is here and only those; the codes and their
    # value names are part of sesam's interface.
    # The values are named as other languages' catalogues name them
    # (%{name}), not as Ruby's format would type them (%<name>s).
    # rubocop:disable-next Style/FormatStringToken
    MESSAGES = {
        # Who may call (Web::Request, SessionRoutes).
        sign_in_required: "sign in, or send a key from this network: " \
                          "Authorization: Bearer KEY",
        user_required: "this needs a user signed in: open your " \
                       "invitation link",
        proof_required: "this needs you to have signed in yourself, " \
                        "just now: sign in again",
        session_required: "this change needs a signed-in session, not " \
                          "a key",
        confirmation_required: "this needs your %{by} to confirm it is you",
        confirmation_unavailable: "this cannot be confirmed by what " \
                                  "you can give here: ask an " \
                                  "administrator",
        cross_origin: "a write from another origin is refused",
        change_refused: "the application refused this change",
        change_conflict: "this changed meanwhile: look again and retry",
        second_refused: "this second proof is refused",
        second_unavailable: "this sign-in needs a second proof none of " \
                            "yours can give: ask an administrator",
        recovery_unavailable: "this link needs your %{by}, which is not " \
                              "offered here: ask for an invitation",
        recovery_passkey_held: "a recovery link cannot add a passkey " \
                               "while you hold one: spend it with a " \
                               "password",
        pending_closed: "this sign-in is not open any more: sign in again",
        too_many_tries: "too many tries: wait, at most %{seconds} " \
                        "seconds, and try again",
        forwarded_conflict: "the proxy's Forwarded and X-Forwarded-For " \
                            "do not name the same client",

        # What is not offered here.
        sign_in_off: "signing in is not configured here",
        password_off: "passwords are not offered here",
        password_elsewhere: "your password is not kept here: change it " \
                            "where it is",
        passkey_off: "passkeys are not configured here",
        security_key_off: "security keys are not offered here: no " \
                          "second proof asks one",
        totp_off: "authenticator apps are not offered here",
        code_off: "codes by mail are not offered here",
        recovery_off: "links are not asked for here",

        # Signing in, and what it is refused for.
        sign_in_refused: "name or password refused",
        password_unavailable: "passwords cannot be checked just now: try " \
                              "again later",
        current_password_refused: "the current password is refused",
        passkey_refused: "passkey refused",
        passkey_unknown: "no such passkey",
        passkey_none: "no passkey of yours can confirm this",
        passkey_not_registered: "this passkey could not be registered",
        passkey_registered: "this passkey is registered already",
        totp_enrolled: "an authenticator app is set up already",
        totp_none: "no authenticator app is set up",
        session_unknown: "no such session",
        code_not_sent: "the code could not be sent: try again later",
        ceremony_closed: "this ceremony is not open: used, lapsed or " \
                         "missing; start again",
        invitation_closed: "this invitation is not open: used, lapsed " \
                           "or replaced by a newer one",
        token_closed: "this link is not open: used, lapsed or withdrawn",

        # A body, and what it lacks.
        body_not_said_json: "body: Content-Type application/json",
        body_not_json: "body: not JSON",
        body_not_object: "body: a JSON object",
        body_too_large: "body: at most %{most} bytes",
        body_not_text: "body: text only (UTF-8, no NUL)",
        password_missing: "password: needed",
        credential_missing: "credential: the authenticator's answer, " \
                            "an object",

        # A new password (Password.refusal).
        password_too_short: "a password is %{shortest} characters at least",
        password_control_characters: "a password has no control characters",
        password_malformed: "a password is valid text (UTF-8)",

        # Users, as an administrator names them (Users).
        user_name_malformed: "bad user name \"%{name}\": ASCII letters, " \
                             "digits, _ . - (48 at most)",
        user_name_reserved: "%{name} is reserved",
        user_exists: "user %{name} exists already",
        user_unknown: "no user %{name}",
        user_locked: "%{name} is locked: unlock them first",
        key_unknown: "%{name} has no key %{id}",
        key_id_malformed: "a key's id is a number: %{id}",
        address_unknown: "%{name} is not known at %{address}",
        address_loopback: "%{address} is every caller through a socket " \
                          "or a proxy here: not one person's",
        address_link_local: "a link-local address names its interface: " \
                            "write %{address}%%IFACE",
        address_interface: "only a link-local address has one: %{address}",
        address_network: "one address, not a network: %{address}",
        address_malformed: "not an IP address: \"%{address}\""
    }.freeze

    # One thing said: a code of MESSAGES and its values, exactly those its
    # English names; anything else is a mistake of sesam's, raised where
    # it is made (KeyError for a code unknown, ArgumentError for values
    # missing or extra).
    Message = Data.define(:code, :values) do
        def self.values_of(code)
            MESSAGES.fetch(code).scan(/%\{(\w+)\}/).flatten.map(&:to_sym)
        end

        def initialize(code:, values: {})
            named = Message.values_of(code)
            unless named.sort == values.keys.sort
                raise ArgumentError, "#{code}: values #{named.inspect}, " \
                                     "given #{values.keys.inspect}"
            end
            super(code:, values: values.dup.freeze)
        end

        # The English, its values in place.
        def to_s = format(MESSAGES.fetch(code), **values)
    end
end
