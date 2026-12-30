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
            # An assertion verified against a record as read: the record
            # (Passkeys::Registered) and the counter the authenticator now
            # says.
            Verified = Data.define(:found, :sign_count) do
                def user = found.user
            end

            # `credential` verified against `keys` as they are read,
            # writing nothing: Verified, or nil as #authenticate! refuses
            # (`user_verification` asked, `stored` for a sign-in alone).
            # #kept! then writes what it moves.
            def verified(credential, challenge, keys, user_verification:,
                         stored: false)
                found, counted = verify(credential, challenge, keys,
                                        user_verification:, stored:)
                found && Verified.new(found:, sign_count: counted.sign_count)
            rescue Carried => e
                raise e.cause
            end

            # The counter `verified` read, moved on (Passkeys#seen!): its
            # user; nil where it moved meanwhile, or the record is gone.
            def kept!(verified, keys)
                verified.user if keys.seen!(verified.found, verified.sign_count)
            end

            private

            # The user `credential` proves, or nil (#authenticate!).
            def checked(credential, challenge, keys, **asked)
                found = verified(credential, challenge, keys, **asked)
                name = found && kept!(found, keys)
                name if name && keys.admitted?(name)
            end

            # The record verified against (Registered) and the verified
            # credential; nil when the signature, the challenge, the
            # origin or the credential is not ours, or the answer is
            # unreadable (#answered).
            def verify(credential, challenge, keys, user_verification:,
                       stored:)
                found = nil
                verified = answered(credential, challenge,
                                    user_verification) do |offered|
                    found = registered!(offered.id, offered.raw_user_handle,
                                        keys, stored, user_verification)
                end
                verified && [found, verified]
            end

            # The gem's verified credential, the block its callback; nil
            # for an answer it refuses or fails on, whatever it raises
            # (a StandardError). What sesam's own code raises in the
            # callback is Carried, raised again.
            def answered(credential, challenge, user_verification, &)
                verified, = @party.verify_authentication(
                    credential, challenge, user_verification:, &
                )
                verified
            rescue Carried
                raise
            rescue StandardError
                nil
            end

            # Whose credential `id` is (the answer's, its user handle
            # `handle`), and the record whose public key checks the
            # signature: the signature proves an authenticator
            # answered, not that this deployment ever agreed to trust it.
            # A proof of the person (`person`: a sign-in, a confirmation)
            # takes a passkey: a security key proves possession alone,
            # whatever a client answering an unoffered challenge says.
            # What sesam raises meanwhile is Carried.
            def registered!(id, handle, keys, stored, person)
                carried do
                    name = keys.owner_of(id)
                    found = name && record_of(keys, name, id)
                    raise WebAuthn::Error, "unregistered" unless found
                    if (stored || person) && !found.discoverable
                        raise WebAuthn::Error, "a security key proves no person"
                    end
                    owned!(name, handle, stored)
                    found
                end
            end

            # `name`'s record of `id`, nil where its owner was removed
            # since the id was read (Passkeys#find refuses a name no
            # user has): unregistered, as a record gone with them is.
            def record_of(keys, name, id)
                keys.find(name, id)
            rescue Users::Error
                nil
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
