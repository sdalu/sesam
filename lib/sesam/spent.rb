# frozen_string_literal: true

require "openssl"

require "sesam/stamp"

module Sesam
    # Values spent once (a token, a ceremony's among them), kept in the
    # store's `spent` table until they would have lapsed anyway: a
    # challenge or a token rides with the client, so dropping it spends
    # it for an honest client only, and one who kept it could replay it
    # (a synced passkey's counter stays at 0 and cannot tell). In the
    # store, so that every process serving the application sees a spend,
    # and a restart forgets none; and in the caller's transaction where
    # one is open, so that a spend is kept with the change it guards, or
    # not at all.
    #
    # A value is kept as its SHA-256, never as it is: a row read back
    # is no token to present.
    class Spent
        # How far apart the clocks of the processes serving one store
        # may be, in seconds: a value stays spent this long past its
        # expiry, since a process whose clock is behind still takes the
        # token until its own clock reaches the expiry.
        SKEW = 300

        def initialize(store)
            @store = store
        end

        # Whether `value` was not spent yet; spent from now on, until
        # `expires` (a Time). Of two spending one value at once, one
        # wins (Store#claim). Each spend removes the rows lapsed by
        # `now` a SKEW ago, so the table holds what is live alone.
        def spend!(value, expires:, now: Time.now)
            @store.transaction do
                @store.delete_before(:spent, :expires_at,
                                     Stamp.ms(now - SKEW))
                @store.claim(:spent, { digest: digest(value),
                                       expires_at: Stamp.ms(expires) })
            end
        end

        # Whether `value` was spent and had not lapsed a SKEW before
        # `now`, spending nothing.
        def spent?(value, now: Time.now)
            row = @store.first(:spent, digest: digest(value))
            !row.nil? && row[:expires_at] >= Stamp.ms(now - SKEW)
        end

        private

        def digest(value) = OpenSSL::Digest.hexdigest("SHA256", value.to_s)
    end
end
