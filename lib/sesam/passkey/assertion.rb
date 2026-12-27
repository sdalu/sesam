# frozen_string_literal: true

require "openssl"

module Sesam
    class Passkey
        # How an assertion is checked against the records (Passkeys):
        # the gem verifies the signature, and calls back for the
        # record, whose lookup and checks are sesam's own code, kept
        # apart from what the gem raises on the answer (Carried), so
        # that a bug of sesam's surfaces. Included by Passkey, whose
        # #authenticate! and #possessed! say what is asked.
        module Assertion
            private

            # The user `credential` proves, or nil (#authenticate!).
            def checked(credential, challenge, keys, **asked)
                found, verified = verify(credential, challenge, keys, **asked)
                return nil unless found &&
                                  keys.seen!(found, verified.sign_count)
                found.user
            rescue Carried => e
                raise e.cause
            end

            # The record verified against (Registered) and the verified
            # credential; nil when the signature, the challenge, the
            # origin or the credential is not ours, or the answer is
            # unreadable. What sesam's own code raises in the callback is
            # Carried.
            def verify(credential, challenge, keys, user_verification:,
                       stored:)
                found = nil
                verified, = @party.verify_authentication(
                    credential, challenge, user_verification:
                ) do |offered|
                    found = registered!(offered.id, offered.raw_user_handle,
                                        keys, stored)
                end
                [found, verified]
            rescue WebAuthn::Error, *UNREADABLE
                nil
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
                    raise WebAuthn::Error, "unregistered" unless found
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
    end
end
