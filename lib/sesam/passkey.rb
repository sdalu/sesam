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
        # An origin no browser would sign at.
        class Error < Sesam::Error; end

        # What reading or verifying an answer the gem cannot read
        # raises: Ruby's own errors on a field of the wrong shape, the
        # gem's checks raised as plain RuntimeError ("invalid type",
        # "invalid id"), truncated binary data (IOError, EOFError among
        # them), and the families of the libraries it decodes and
        # verifies with (CBOR, COSE, BinData, OpenSSL, the attestation
        # formats). Rescued around the gem's work on the answer alone:
        # what sesam's own code raises inside it is Carried.
        UNREADABLE = [
            ArgumentError, TypeError, NoMethodError, KeyError, IOError,
            RuntimeError, JSON::ParserError, CBOR::UnpackError,
            CBOR::TypeError, COSE::Error, BinData::ValidityError,
            OpenSSL::OpenSSLError, OpenSSL::SignatureAlgorithm::Error,
            TPM::KeyAttestation::Error, AndroidKeyAttestation::Error,
            SafetyNetAttestation::Error
        ].freeze

        # A failure of sesam's own inside the gem's verification (the
        # callback looking the credential up: the store's, or a bug of
        # sesam's), carried past the rescue of what the gem raises, and
        # raised again as it was (its cause).
        class Carried < StandardError; end

        # An origin: https and a host, else http on localhost, which
        # browsers count as secure; no path.
        ORIGIN = %r{\A(?:https://[^/\s:]+|http://localhost)(?::\d+)?\z}

        # `given` as an origin, a trailing slash taken off; Error for
        # one no browser would sign at. The application's configured
        # one, never read from a request: WebAuthn binds a credential to
        # the origin the browser sees, and behind a proxy the request
        # says what the proxy wrote.
        def self.origin!(given)
            text = given.to_s.strip.chomp("/")
            return text if ORIGIN.match?(text)
            raise Error, "origin: https://HOST[:PORT], no path, " \
                         "not #{given.inspect}"
        end

        # The one passkeys are bound to.
        attr_reader :origin

        # name: what the browser shows when it asks for a finger.
        # handle: what each user's handle is derived from, before their
        # name; the application's own, since a handle changed makes
        # every device register a second credential for the same user.
        def initialize(origin, name: "Sesam", handle: "sesam/")
            @origin = Passkey.origin!(origin)
            @handle = handle
            @party = WebAuthn::RelyingParty.new(
                allowed_origins: [@origin], id: URI(@origin).host, name:
            )
        end

        # The options for navigator.credentials.create; keys: the
        # store's Passkeys. `discoverable`: stored by the authenticator,
        # so it can be offered later without being told whom we look for
        # (a passkey); false for a security key kept as a second factor,
        # offered by its id, which most keys cannot store.
        def registration_for(name, keys, discoverable: true)
            @party.options_for_registration(
                user: { id: handle_for(name), name:, display_name: name },
                authenticator_selection: { resident_key: resident(discoverable),
                                           user_verification:
                                               "preferred" },
                # Asked for, or Firefox on Android never passes the
                # resident key on and the passkey cannot sign in.
                extensions: { credProps: true },
                # A device registered already says so rather than
                # registering twice.
                exclude: keys.of(name).map(&:id)
            )
        end

        # The id registered; WebAuthn::Error when it does not verify,
        # an answer the gem cannot even read included, or when another
        # user holds the credential (Passkeys::Error). What else the
        # store raises propagates. kept: `label` (Passkey.label),
        # `discoverable` (true unless said).
        def register!(name, credential, challenge, keys, **kept)
            verified = registration(credential, challenge)
            keys.add(name, id: verified.id,
                           public_key: verified.public_key,
                           sign_count: verified.sign_count,
                           **kept, label: Passkey.label(kept[:label]))
            verified.id
        rescue Passkeys::Error => e
            raise WebAuthn::Error, "not registered (#{e.class})"
        end

        # The options for navigator.credentials.get. No allow-list to
        # sign in (`allow` nil): naming the credentials we accept would
        # tell anybody which users exist. A user already known (a
        # second factor, a confirmation) is offered their own ids, so a
        # key that stores none still answers. `user_verification`:
        # "required" where the assertion proves the person, not only
        # the device.
        def authentication(allow: nil, user_verification: "preferred")
            @party.options_for_authentication(allow:, user_verification:)
        end

        # The user this assertion proves, or nil: a signature that does
        # not verify, a credential nobody here registered, a challenge
        # not ours, are all one ordinary refusal; so is one the
        # authenticator did not verify its user for, where
        # `user_verification` asks it; one whose user handle names
        # another user than the credential's owner; and, to sign in
        # (`stored`), one returning no user handle, or a security key,
        # which is a second factor and no way in alone, whatever its
        # authenticator kept; and one whose record's counter moved, or
        # which was removed, since it was read (Passkeys#seen!).
        # What the store raises propagates.
        def authenticate!(credential, challenge, keys,
                          user_verification: false, stored: false)
            found, verified = verify(credential, challenge, keys,
                                     user_verification:, stored:)
            return nil unless found && keys.seen!(found, verified.sign_count)
            found.user
        rescue Carried => e
            raise e.cause
        end

        # A label is shown to its owner alone (Label).
        def self.label(given) = Label.of(given)

        private

        def resident(discoverable) = discoverable ? "required" : "discouraged"

        # The gem's verified registration; WebAuthn::Error for an answer
        # it cannot read.
        def registration(credential, challenge)
            @party.verify_registration(credential, challenge,
                                       user_verification: false)
        rescue *UNREADABLE => e
            raise WebAuthn::Error, "unreadable answer (#{e.class})"
        end

        # The record verified against (Registered) and the verified
        # credential; nil when the signature, the challenge, the origin
        # or the credential is not ours, or the answer is unreadable.
        # What sesam's own code raises in the callback is Carried.
        def verify(credential, challenge, keys, user_verification:, stored:)
            found = nil
            verified, = @party.verify_authentication(
                credential, challenge, user_verification:
            ) do |offered|
                found = registered!(offered.id, offered.raw_user_handle, keys,
                                    stored)
            end
            [found, verified]
        rescue WebAuthn::Error, *UNREADABLE
            nil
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

        # Whose credential `id` is (the answer's, its user handle
        # `handle`), and the record whose public key checks the
        # signature: the signature proves an authenticator
        # answered, not that this deployment ever agreed to trust it.
        # What sesam raises meanwhile is Carried.
        def registered!(id, handle, keys, stored)
            carried do
                name = keys.owner_of(id)
                found = name && keys.find(name, id)
                raise WebAuthn::Error, "unregistered credential" unless found
                if stored && !found.discoverable
                    raise WebAuthn::Error, "a security key signs no one in"
                end
                owned!(name, handle, stored)
                found
            end
        end

        # The block's value; what it raises carried (Carried) but for a
        # WebAuthn::Error, a refusal sesam's checks make on purpose.
        def carried
            yield
        rescue WebAuthn::Error
            raise
        rescue StandardError
            raise Carried, "sesam's own failure"
        end

        # The user handle returned names the credential's owner; to sign
        # in (`stored`) it is there, as a discoverable credential always
        # returns it. A security key kept as a second proof may return
        # none.
        def owned!(name, handle, stored)
            return if handle.nil? && !stored
            return if handle && OpenSSL.secure_compare(handle,
                                                       raw_handle_for(name))
            raise WebAuthn::Error, "a user handle not the owner's"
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
            # inside a grapheme.
            def self.of(given)
                kept = 0
                label = trimmed(given).first(LABEL).take_while do |grapheme|
                    (kept += grapheme.length) <= LABEL_CODES
                end.join
                label.empty? ? nil : label
            end

            # `given`'s graphemes, control characters out, and those that
            # are blank (spaces, invisible marks alone) gone at either end:
            # judged by grapheme, so the tags that make a flag, invisible on
            # their own, stay with it.
            def self.trimmed(given)
                graphemes = given.to_s.gsub(/[[:cntrl:]]/, "")
                                 .each_grapheme_cluster.to_a
                graphemes.shift while graphemes.first&.match?(BLANK)
                graphemes.pop while graphemes.last&.match?(BLANK)
                graphemes
            end
        end
    end
end
