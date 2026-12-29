# frozen_string_literal: true

require "securerandom"

module Sesam
    module Web
        # A code sent by mail (or any way the application has), where
        # a list names code (Settings#confirms) and the application
        # asks it
        # (second_by, confirm_by): sesam makes it, the
        # application hands it over (Hooks#send_code), and the
        # caller gives it back with the `sent` token that names it.
        # Signed, not stored: the token carries the code's keyed digest,
        # never the code, so its holder cannot work it out, and serves
        # once, for one purpose: a sign-in's code confirms nothing. A
        # sign-in's carries the keyed digest of its pending token too: it
        # completes that pending sign-in alone.
        class CodeRoutes < Part
            DIGITS = 6

            ROUTES = [Route.open_to_all(:post, "/session/second/code",
                                        :second_code),
                      Route.new(:post, "/session/confirm/code",
                                :confirm_code)].freeze

            # A code for the pending sign-in, sent: 202 `sent`.
            def second_code
                seconds = part(SecondRoutes)
                identity, kinds = part(Pending).read!
                seconds.second_kind!(kinds, own_proof.kind)
                code_sent!(identity.name, :second)
            end

            # A code to confirm the caller (confirm!), sent.
            def confirm_code
                name = sesam_request.user!
                offered!
                code_sent!(name, :confirm)
            end

            # Whether `code` is the one `sent` names, for `name` and
            # `why`, still open: spent if so. Each wrong one counts
            # against the token, closed past code_guesses
            # (Settings#limits). Spent in the
            # request's store (Request#store).
            def holds?(name, code, sent, why)
                code_held?(name, code, sent, why) && code_spent!(sent, why)
            end

            # Whether `code` is the one `sent` names, as #holds? checks
            # it, its guess counted, its token not spent (#code_spent!).
            # `sent` is kept for its refusal (#refused_spent!).
            def code_held?(name, code, sent, why)
                @checked = sent.to_s
                store do |store|
                    found = code_open(name, sent.to_s, why, store) or
                        next false
                    guessed(sent.to_s) { code_is?(code, *found) }
                end
            end

            # The token `sent` for `why` spent; false where it was
            # meanwhile. In the request's store.
            def code_spent!(sent, why)
                store do |store|
                    !tokens.spend!(purpose(why), sent.to_s, store:,
                                                            held:).nil?
                end
            end

            # A refused code's token (`name`'s for `why`, the one
            # checked: #code_held?, whatever Hash gave it to confirm!),
            # spent alone once its guesses are out: in the store,
            # outside the transaction the refusal rolled back, so that no
            # window passing and no restart forgetting the count opens
            # it again.
            def refused_spent!(name, why)
                sent = @checked
                return unless sent && guessed_out?(sent)
                store do |store|
                    found = tokens.read(purpose(why), sent, store:, held:)
                    next unless found&.user == name
                    tokens.spend!(purpose(why), sent, store:, held:)
                end
            end

            private

            # The block, a guess at the code `sent` names, counted
            # against its guesses first: whether it held, false without
            # it where they are out; a right one taken back.
            def guessed(sent)
                key = limits.guesses_key(sent)
                now = Throttle.now
                return false if sesam.throttle.attempt!(key, guesses, now:)
                held = yield
                sesam.throttle.release!(key, now) if held
                held
            end

            # A new code for `name`, `why` (:second, :confirm),
            # handed to the application; 202 with its `sent` token.
            # 429 past codes_sent a window; 422 code_not_sent where the
            # application could not: anything but true from
            # send_code, so a forgotten return sends no `sent`
            # token for a code nobody received. The send is counted
            # before the hand-over, so that sends at once are let
            # through codes_sent at most, and given back where it
            # failed: a code nobody received holds back none.
            def code_sent!(name, why)
                now = code_sends!(name, why)
                code = SecureRandom.random_number(10**DIGITS)
                                   .to_s.rjust(DIGITS, "0")
                sent = code_token(name, why, code)
                handed = true.equal?(hook(:send_code, name, code, why))
                sesam_request.refuse(422, :code_not_sent) unless handed
                status(202)
                answer({ sent: })
            ensure
                code_unsent!(name, why, now) if now && !handed
            end

            # Counted by name and why: who holds the password spends
            # none of the owner's confirmations' codes. When it was
            # counted (#code_unsent!).
            def code_sends!(name, why)
                key = limits.sends_key(name, why)
                now = Throttle.now
                wait = sesam.throttle.attempt!(key, sesam.limits.codes_sent,
                                               now:)
                limits.too_many!(wait) if wait
                now
            end

            # The send #code_sends! counted at `now` given back.
            def code_unsent!(name, why, now)
                sesam.throttle.release!(limits.sends_key(name, why), now)
            end

            def guesses = sesam.limits.code_guesses

            # Whether the code `sent` names took its guesses.
            def guessed_out?(sent)
                key = limits.guesses_key(sent)
                !sesam.throttle.retry_in(key, guesses).nil?
            end

            # The token of the purpose a code for `why` waits on
            # (Proofs::Code#purpose) naming the code and what it is sent
            # for (#sent_for).
            def code_token(name, why, code)
                nonce = SecureRandom.urlsafe_base64(12)
                data = "#{nonce}:#{digest(nonce, code)}:#{sent_for(why)}"
                token_for(purpose(why), name, data:)
            end

            # The token purpose of a code sent for `why`.
            def purpose(why) = own_proof.purpose(why)

            # The keyed digest of `code` with `nonce`, under the kind's
            # name.
            def digest(nonce, code)
                tokens.digest(own_proof.kind, "#{nonce}:#{code}")
            end

            # Whether `code` is the one whose keyed digest, with
            # `nonce`, is `digest`: compared in constant time.
            def code_is?(code, nonce, digest)
                given = digest(nonce, code)
                OpenSSL.fixed_length_secure_compare(given, digest)
            end

            # The nonce and digest `sent` carries, where it is a code
            # for `why`, `name`'s, open (Tokens#read), sent for what the
            # body gives (#sent_for) and not guessed at past
            # code_guesses; nil else.
            def code_open(name, sent, why, store)
                return if guessed_out?(sent)
                found = tokens&.read(purpose(why), sent, store:, held:)
                nonce, digest, bound = found&.data&.split(":", 3)
                [nonce, digest] if found&.user == name && sent_for?(why, bound)
            end

            # Whether `bound`, what a code's token carries, is what a code
            # for `why` is sent for here (#sent_for): compared in constant
            # time.
            def sent_for?(why, bound)
                !bound.nil? && OpenSSL.secure_compare(bound, sent_for(why))
            end

            # What a code for `why` is sent for: a sign-in's, the keyed
            # digest of the body's pending token; a confirmation's,
            # nothing ("").
            def sent_for(why)
                return "" unless why == :second
                tokens.digest("#{own_proof.kind}.pending", part(Pending).token)
            end
        end
    end
end
