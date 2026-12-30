# frozen_string_literal: true

require "base64"
require "openssl"
require "securerandom"

require "sesam/opaque"
require "sesam/proofs"
require "sesam/signed"
require "sesam/spent"
require "sesam/stamp"

module Sesam
    # sesam's one token service: a token is for one purpose
    # (PURPOSES), names a user and carries data (any text: the address
    # to confirm, a sealed secret), lasting at most its purpose's
    # longest, from the moment it was issued, which it carries. Signed,
    # not stored, under a key derived from the secret and the purpose,
    # so that no token passes for another purpose's, nor for a session
    # cookie. It carries the user's generations its
    # purpose binds it to (Users#gens), so that ending the user's
    # sessions, or what was given on their behalf, ends it, and a name
    # removed and added again holds none of the old ones; and it is
    # spent once in the store (Spent), in the caller's transaction.
    class Tokens
        include Opaque

        # A purpose: its name, the longest a token lasts (seconds), and
        # the generations it is bound to: none, the user's sessions
        # generation and their given one (:given), or their sessions
        # and ways generations (:ways: what waits between two calls, a
        # pending step, a ceremony, an enrolment, a mailed code, closed
        # by a change of a way in kept meanwhile) (Users#gens).
        Purpose = Data.define(:name, :longest, :bind)

        # The longest any token lasts, in seconds: an application's.
        LONGEST = 86_400

        # An application's purpose: "app." and a word ("app.email").
        APP = /\Aapp\.[a-z][a-z0-9_-]{0,59}\z/

        # The kinds of a passkey's ceremony, one per role it answers in:
        # each a purpose (ceremony.KIND) and a cookie of its own
        # (Session#ceremony_name).
        CEREMONIES = %w[sign_in register register_key confirm second
                        invited invite_key].freeze

        # sesam's purposes: a link, a pending second proof, those each
        # proof kind waits on (Proof#purposes), and the ceremonies
        # (CEREMONIES), a sign-in's naming no user.
        PURPOSES = [
            ["link", 900, :given],
            ["second", 600, :ways],
            *Proofs.purposes,
            *CEREMONIES.map do |kind|
                ["ceremony.#{kind}", 300, kind == "sign_in" ? :none : :ways]
            end
        ].to_h { [it[0], Purpose.new(*it).freeze] }.freeze

        # Random bytes in each token, so that two made for the same
        # purpose, user, data and millisecond differ: spending one
        # leaves the other.
        NONCE = 12

        # A token read back: whose, with what, lasting until when.
        Token = Data.define(:user, :data, :expires)

        # secret: a String of 32 bytes or more, or [current, *previous]
        # of them (Signed.secrets; ArgumentError else): tokens are signed
        # under the current one and read under any.
        def initialize(secret)
            @secrets = Signed.secrets(secret)
            freeze
        end

        # The purpose `name` is (PURPOSES, or an application's: APP);
        # ArgumentError for none.
        def self.purpose(name)
            PURPOSES.fetch(name.to_s) do
                raise ArgumentError, "purpose: #{name.inspect} is none" unless
                    APP.match?(name.to_s)
                Purpose.new(name.to_s, LONGEST, :given)
            end
        end

        # A token for `purpose` naming `user` (a user of `store`,
        # ArgumentError else, but for a purpose bound to none),
        # carrying `made`'s `data:` ("" unless given), lasting its
        # `seconds:` (1 to the purpose's longest, which it is unless
        # given), bound to `gens:` where given (an Identity's, as its
        # proof read them), else to the user's as they are now.
        def issue(purpose, user, store:, now: Time.now, **made)
            kind = Tokens.purpose(purpose)
            data, seconds = made_of(kind, **made.except(:gens))
            gens = bound_for(kind, user, store, made[:gens]) or
                raise ArgumentError, "user: #{user.inspect} is none"
            Signed.stamp(payload(user, gens, now, data), now + seconds,
                         keys(kind).first)
        end

        # The token for `purpose` (Token), or nil: forged, lapsed,
        # another purpose's, its user gone, its generations ended,
        # spent, issued more than Spent::SKEW ahead of `now`, or
        # lasting past its issue and its purpose's longest, alike.
        # Spends nothing. `held`: generations by user name (a
        # Change's, as it compared them before renewing its user's
        # ways: Request#held), which a token of one of them is checked
        # against rather than the row, so the change spending it does
        # not close it by its own renewal.
        def read(purpose, token, store:, now: Time.now, held: {})
            kind = Tokens.purpose(purpose)
            found = opened(kind, token, now) or return nil
            user, gens, carried, expires = found
            return nil unless bound_for(kind, user, store, held[user]) == gens
            return nil if Spent.new(store).spent?(token, now:)
            Token.new(user:, data: text(carried), expires:)
        rescue ArgumentError
            nil
        end

        # The token for `purpose` as #read finds it, spent once in
        # `store` (in the caller's transaction where one is open); nil
        # for one #read refuses, or spent meanwhile. Judged at `now`,
        # else at the moment the transaction holds the store: a spend
        # that waited for the lock judges a lapse as it is then.
        def spend!(purpose, token, store:, now: nil, held: {})
            store.transaction do
                now ||= Time.now
                found = read(purpose, token, store:, now:, held:)
                spent = found && Spent.new(store).spend!(
                    token, expires: found.expires, now:
                )
                spent ? found : nil
            end
        end

        # A keyed digest of `text` for `purpose` (hex), for what a token
        # carries that its holder must not read back (a mailed code):
        # under a key of its own, never a stamp's, from the current
        # secret alone: what carries a digest lasts minutes, and one made
        # before a rotation is asked again.
        def digest(purpose, text)
            under = OpenSSL::HMAC.digest("SHA256", @secrets.first,
                                         "sesam token #{purpose}.digest")
            OpenSSL::HMAC.hexdigest("SHA256", under, text)
        end

        private

        # The data and seconds a token is made with; ArgumentError for
        # seconds out of the purpose's bounds.
        def made_of(kind, data: "", seconds: nil)
            seconds ||= kind.longest
            return [data, seconds] if (1..kind.longest).cover?(seconds)
            raise ArgumentError, "seconds: 1 to #{kind.longest}"
        end

        # The generations a token of `kind` for `user` carries, as one
        # field ("" for none, SESSIONS or SESSIONS.GIVEN); nil for no
        # such user, or one locked (Users#lock!).
        def bound(kind, user, store)
            return "" if kind.bind == :none
            users = Users.new(store)
            gens = users.gens(user) or return nil
            bound_of(kind, gens) unless users.locked?(user)
        end

        # The user, generations, data and expiry `token` opens to for
        # `kind` at `now`; nil for one forged, lapsed, of another form,
        # or out of time (#timely?). Its issue time is the payload's,
        # signed with it: an expiry alone would let a token issued
        # ahead of now pass while it lasts less than the longest.
        def opened(kind, token, now)
            found = Signed.opened(token, now, keys(kind)) or return nil
            value, expires = found
            user, gens, issued, _nonce, carried = value.split(":", 5)
            return nil unless carried &&
                              timely?(kind, Integer(issued, 10), expires, now)
            [user, gens, carried, expires]
        end

        # Whether a token of `kind` issued at `issued` (milliseconds),
        # lasting until `expires`, was issued no more than Spent::SKEW
        # ahead of `now`, and lasts no longer than its purpose's longest.
        def timely?(kind, issued, expires, now)
            at = Stamp.time(issued)
            at <= now + Spent::SKEW && expires <= at + kind.longest
        end

        # The field a token of `kind` for `user` carries: from `given`
        # (Users::Gens) where given, else from the user's row now.
        def bound_for(kind, user, store, given)
            given ? bound_of(kind, given) : bound(kind, user, store)
        end

        # The field `gens` (Users::Gens) gives a token of `kind`.
        def bound_of(kind, gens)
            case kind.bind
            when :none then ""
            when :ways then "#{gens.sessions}.#{gens.ways}"
            else "#{gens.sessions}.#{gens.given}"
            end
        end

        # NAME:GENS:ISSUED:NONCE:DATA, issued at `now` (milliseconds,
        # Stamp.ms), the nonce and the data base64url; the data text,
        # UTF-8 (ArgumentError else).
        def payload(user, gens, now, data)
            unless data.to_s.dup.force_encoding("UTF-8").valid_encoding?
                raise ArgumentError, "data: text, UTF-8"
            end
            "#{user}:#{gens}:#{Stamp.ms(now)}:" \
                "#{base64(SecureRandom.bytes(NONCE))}:#{base64(data.to_s)}"
        end

        def base64(bytes) = Base64.urlsafe_encode64(bytes, padding: false)

        def text(carried)
            Base64.urlsafe_decode64(carried).force_encoding("UTF-8")
        end

        # The keys of `kind`'s tokens, the current secret's first.
        def keys(kind)
            purpose = "sesam token #{kind.name}"
            @secrets.map { OpenSSL::HMAC.digest("SHA256", it, purpose) }
        end
    end
end
