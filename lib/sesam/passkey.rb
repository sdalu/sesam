# frozen_string_literal: true

require "base64"
require "json"
require "openssl"
require "uri"

begin
    require "webauthn"
rescue LoadError
    raise LoadError, "sesam/passkey needs the webauthn gem: add it to " \
                     "the application's Gemfile"
end

require "sesam"
require "sesam/passkey/assertion"
require "sesam/passkey/origin"

module Sesam
    # The WebAuthn half of who is calling, beside a password and an
    # API key. The caller holds a private key that never leaves the
    # authenticator, the database keeps the public half (Passkeys), and
    # the proof is a signature over a challenge just made up, bound to
    # the origin: nothing here, in a backup or in a log, signs.
    #
    # A passkey is per device and no program can present one, so a
    # password or an invitation (Users#invite) stays the way back in,
    # and a key what a script sends.
    #
    # Registering is something a user does to themselves, signed in
    # (by an invitation the first time): a ceremony that could create a
    # user would be an open door with more steps. Signing in asks for
    # no name: the authenticator offers what it holds for the origin,
    # and the credential's id says whose it is. A user removed takes
    # their passkeys along.
    class Passkey
        include Assertion

        # An origin no browser would sign at.
        class Error < Sesam::Error; end

        # A failure of sesam's own inside the gem's verification (the
        # callback looking the credential up: the store's, or a bug of
        # sesam's), carried past the rescue of what the gem raises, and
        # raised again as it was (its cause). Anything else raised
        # while the gem reads or verifies an answer is the answer's:
        # Ruby's own errors on a field of the wrong shape or size
        # (TypeError, IndexError, RangeError), the gem's checks raised
        # as plain RuntimeError, truncated binary data, the families of
        # the libraries it decodes and verifies with (CBOR, COSE,
        # BinData, OpenSSL, the attestation formats), and whatever a
        # later release adds: a refused answer (#unreadable!), since
        # nothing an answer holds may make a 500.
        class Carried < StandardError; end

        # `given` as an origin (Origin.of), a trailing slash taken off;
        # Error for one no browser would sign at, or writes otherwise. The
        # application's configured one, never read from a request:
        # WebAuthn binds a credential to the origin the browser sees, and
        # behind a proxy the request says what the proxy wrote.
        def self.origin!(given) = Origin.of(given)

        # The one passkeys are bound to.
        attr_reader :origin

        # name: what the browser shows when it asks for a finger.
        # handle: what each user's handle is derived from, before their
        # name; the application's own, kept: a passkey registered under
        # another signs in and confirms no more, and its device, holding
        # it, registers none in its place until it is removed.
        # Both frozen copies: the caller's String changed after changes
        # nothing here.
        def initialize(origin, name: "Sesam", handle: "sesam/")
            @origin = Passkey.origin!(origin)
            @handle = -handle.to_s
            @party = WebAuthn::RelyingParty.new(
                allowed_origins: [@origin], id: URI(@origin).host,
                name: -name.to_s
            )
        end

        # The options for navigator.credentials.create, made of `name` as
        # `keys` (the store's Passkeys) keeps it, whatever its case given
        # (Passkeys#found!): the handle is checked against the owner's
        # name as kept (#owned!). `discoverable`: stored by the
        # authenticator, so it can be offered later without being told
        # whom we look for (a passkey); false for a security key kept as
        # a second factor, offered by its id, which most keys cannot
        # store. A passkey is a way in alone, so its authenticator must
        # verify its user ("required", checked by #register!); a security
        # key proves possession, verification only preferred.
        # `excluding`: the user's credentials named, so that a device
        # registered already says so rather than registering twice; false
        # where registering drops them, the device to register again
        # being one of theirs. For a passkey, their passkeys alone, so
        # that a security key can become one.
        def registration_for(name, keys, discoverable: true, excluding: true)
            name = keys.found!(name)
            @party.options_for_registration(
                user: { id: handle_for(name), name:, display_name: name },
                authenticator_selection: selection(discoverable),
                # Asked for, or Firefox on Android never passes the
                # resident key on and the passkey cannot sign in.
                extensions: { credProps: true },
                exclude: excluding ? held(name, keys, discoverable) : []
            )
        end

        # The id registered; WebAuthn::Error when it does not verify,
        # an answer the gem cannot even read included, a passkey
        # (`discoverable`) whose authenticator did not verify its user
        # among them, or for no user (Passkeys::Error); Passkeys::Taken
        # for a credential id registered already. What else the store
        # raises propagates.
        # kept: `label` (Passkey.label), `discoverable` (true unless
        # said).
        def register!(name, credential, challenge, keys, **kept)
            verified = registration(credential, challenge,
                                    kept.fetch(:discoverable, true))
            keys.add(name, id: verified.id,
                           public_key: verified.public_key,
                           sign_count: verified.sign_count,
                           **kept, label: Passkey.label(kept[:label]))
            verified.id
        rescue Passkeys::Error => e
            raise if e.is_a?(Passkeys::Taken)
            raise WebAuthn::Error, "not registered (#{e.class})"
        end

        # The options for navigator.credentials.get proving the person,
        # their authenticator verifying them (a PIN, a finger): to sign
        # in, or to confirm. No allow-list to sign in (`allow` nil):
        # naming the credentials we accept would tell anybody which
        # users exist. A user already known (a confirmation) is offered
        # the ids of their passkeys alone: a security key's answer
        # proves no person, and #authenticate! refuses it.
        def authentication(allow: nil)
            @party.options_for_authentication(allow:,
                                              user_verification: "required")
        end

        # The options for a second step, which proves possession of a
        # device of the user's alone: their own ids, user verification
        # not asked, so a security key without a PIN answers.
        def possession(allow:)
            @party.options_for_authentication(allow:,
                                              user_verification: "discouraged")
        end

        # The user this assertion proves, the person verified by their
        # authenticator, or nil: a signature that does not verify, a
        # credential nobody here registered, a challenge not ours, are
        # all one ordinary refusal; so is one the authenticator did not
        # verify its user for; a security key's, a second factor and no
        # proof of the person, whatever its authenticator kept or says;
        # one whose user handle names another user than the
        # credential's owner; to sign in (`stored`), one returning no
        # user handle; one whose user is locked (Users#lock!); and one
        # whose record's counter moved, or which
        # was removed, since it was read (Passkeys#seen!). What the
        # store raises propagates.
        def authenticate!(credential, challenge, keys, stored: false)
            checked(credential, challenge, keys, user_verification: true,
                                                 stored:)
        end

        # The user this assertion proves possession of a device of, as
        # #authenticate! refuses, but for user verification, not asked
        # (#possession): a second step's, after a first proof of the
        # person.
        def possessed!(credential, challenge, keys)
            checked(credential, challenge, keys, user_verification: false,
                                                 stored: false)
        end

        # A label is shown to its owner alone (Label).
        def self.label(given) = Label.of(given)

        private

        # The ids of `name`'s credentials that would make a registration
        # a second one of the same: their passkeys, and their security
        # keys too where a security key registers.
        def held(name, keys, discoverable)
            keys.of(name).select { it.discoverable || !discoverable }.map(&:id)
        end

        # The authenticator a registration asks for: one storing the
        # credential and verifying its user for a passkey, neither
        # needed of a security key.
        def selection(discoverable)
            if discoverable
                { resident_key: "required", user_verification: "required" }
            else
                { resident_key: "discouraged", user_verification: "preferred" }
            end
        end

        # The gem's verified registration, its user verified where it
        # is a passkey (`discoverable`), its id the one attested
        # (#attested!); WebAuthn::Error for an answer it cannot read,
        # or fails on otherwise (#unreadable!).
        def registration(credential, challenge, discoverable)
            verified = @party.verify_registration(
                credential, challenge, user_verification: discoverable
            )
            attested!(verified, credential)
            verified
        rescue Carried
            raise
        rescue StandardError => e
            unreadable!(e)
        end

        # WebAuthn::Error unless the answer's `id` and `rawId` are both the
        # credential id its authenticator attested, in base64url without
        # padding: the gem compares the two with each other alone, and an
        # id spelled otherwise, or made up, would be registered beside
        # the one it is.
        def attested!(verified, credential)
            id = verified.response.authenticator_data.credential.id
            written = Base64.urlsafe_encode64(id, padding: false)
            return if credential.values_at("id", "rawId").all?(written)
            raise WebAuthn::Error, "an id not the one attested"
        end

        # WebAuthn::Error for `error`, which the gem raised on an answer:
        # one it raises on purpose as it is, any other as unreadable,
        # by its class.
        def unreadable!(error)
            raise error if error.is_a?(WebAuthn::Error)
            raise WebAuthn::Error, "unreadable answer (#{error.class})"
        end

        # Stable, opaque, derived rather than stored: the same on every
        # device and after every restart. A digest, not the name,
        # since the authenticator keeps it and may show it; base64url,
        # because the gem writes it into JSON as given.
        def handle_for(name)
            Base64.urlsafe_encode64(raw_handle_for(name), padding: false)
        end

        # The handle's bytes, as the authenticator returns them.
        def raw_handle_for(name)
            OpenSSL::Digest.digest("SHA256", "#{@handle}#{name}")
        end
    end

    class Passkey
        # What a passkey's label may be: short, and text.
        module Label
            # The graphemes a label keeps, and the code points they may
            # make up (a grapheme may be many): what a varchar(255) holds.
            LABEL = 60
            LABEL_CODES = 255
            # A grapheme that shows nothing.
            BLANK = /\A[\p{Space}\p{Cf}]+\z/

            # A label is shown to its owner alone: short, and text; nil for
            # none, which the page names in its own language. Spaces and
            # invisible marks at either end go (a zero-width space alone is
            # no label); those inside stay, a joiner being part of an emoji.
            # Cut at LABEL graphemes and LABEL_CODES code points, never
            # inside a grapheme, a blank the cut leaves last gone too.
            def self.of(given)
                kept = 0
                label = trimmed(given).first(LABEL).take_while do |grapheme|
                    (kept += grapheme.length) <= LABEL_CODES
                end
                ended(label)
                label.empty? ? nil : label.join
            end

            # `given`'s graphemes, control characters and what is no text
            # (bytes not valid in its encoding) out, and those that are
            # blank (spaces, invisible marks alone) gone at either end:
            # judged by grapheme, so the tags that make a flag, invisible on
            # their own, stay with it.
            def self.trimmed(given)
                text = given.to_s.encode("UTF-8", invalid: :replace,
                                                  undef: :replace, replace: "")
                graphemes = text.gsub(/[[:cntrl:]]/, "")
                                .each_grapheme_cluster.to_a
                graphemes.shift while graphemes.first&.match?(BLANK)
                ended(graphemes)
            end

            # `graphemes`, those blank at its end taken off.
            def self.ended(graphemes)
                graphemes.pop while graphemes.last&.match?(BLANK)
                graphemes
            end
        end
    end
end
