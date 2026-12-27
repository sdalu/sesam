# frozen_string_literal: true

require "securerandom"

module Sesam
    module Web
        # A code sent by mail (or any way the application has), where
        # it offers one (Settings#proofs "code") and names it
        # (sesam_second_by, sesam_confirm_by): sesam makes it, the
        # application hands it over (Hooks#sesam_send_code), and the
        # caller gives it back with the `sent` token that names it.
        # Signed, not stored: the token carries the code's keyed digest,
        # never the code, so its holder cannot work it out, and serves
        # once, for one purpose: a sign-in's code confirms nothing.
        class CodeRoutes < Part
            # Guesses a code takes before it closes, and codes sent a
            # name a window.
            GUESSES = 5
            SENDS = 3

            DIGITS = 6

            ROUTES = [Route.open_to_all(:post, "/session/second/code",
                                        :second_code),
                      Route.new(:post, "/session/confirm/code",
                                :confirm_code)].freeze

            # A code for the pending sign-in, sent: 202 `sent`.
            def second_code
                seconds = part(SecondRoutes)
                name, _first, kinds = seconds.pending!
                seconds.second_kind!(kinds, "code")
                sesam_code_sent!(name, :second)
            end

            # A code to confirm the caller (sesam_confirm!), sent.
            def confirm_code
                name = sesam_request.user!
                sesam_request.refuse(404, :code_off) unless
                    sesam.proofs.offers?("code")
                sesam_code_sent!(name, :confirm)
            end

            # Whether `code` is the one `sent` names, for `name` and
            # `why`, still open: spent if so. Each wrong one counts
            # against the token, closed past GUESSES. Spent in `store`
            # where one is held open.
            def holds?(name, code, sent, why, store = nil)
                in_store(store) do |held|
                    sesam_code_holds?(name, code, sent.to_s, why, held)
                end
            end

            private

            def sesam_code_holds?(name, code, sent, why, store)
                found = sesam_code_open(name, sent, why, store) or
                    return false
                key = "code:#{sent}"
                now = Throttle.now
                return false if sesam.throttle.attempt!(key, GUESSES, now:)
                return false unless sesam_code_is?(code, *found)
                sesam.throttle.release!(key, now)
                !tokens.spend!("code.#{why}", sent, store:).nil?
            end

            # A new code for `name`, `why` (:second, :confirm),
            # handed to the application; 202 with its `sent` token.
            # 429 past SENDS a window; 422 code_not_sent where the
            # application could not.
            def sesam_code_sent!(name, why)
                sesam_code_sends!(name, why)
                code = SecureRandom.random_number(10**DIGITS)
                                   .to_s.rjust(DIGITS, "0")
                sent = sesam_code_token(name, why, code)
                unless sesam_send_code(name, code, why)
                    sesam_request.refuse(422, :code_not_sent)
                end
                status(202)
                answer({ sent: })
            end

            # Counted by name and why: who holds the password spends
            # none of the owner's confirmations' codes.
            def sesam_code_sends!(name, why)
                key = "send:#{why}:#{name.downcase}"
                wait = sesam.throttle.attempt!(key, SENDS)
                limits.too_many!(wait) if wait
            end

            # The token of the purpose "code.WHY" naming the code.
            def sesam_code_token(name, why, code)
                nonce = SecureRandom.urlsafe_base64(12)
                data = "#{nonce}:#{tokens.digest("code", "#{nonce}:#{code}")}"
                sesam.store do |store|
                    tokens.issue("code.#{why}", name, store:, data:)
                end
            end

            # Whether `code` is the one whose keyed digest, with
            # `nonce`, is `digest`: compared in constant time.
            def sesam_code_is?(code, nonce, digest)
                given = tokens.digest("code", "#{nonce}:#{code}")
                OpenSSL.fixed_length_secure_compare(given, digest)
            end

            # The nonce and digest `sent` carries, where it is a code
            # for `why`, `name`'s, open (Tokens#read) and not guessed at
            # past GUESSES; nil else.
            def sesam_code_open(name, sent, why, store)
                return if sesam.throttle.retry_in("code:#{sent}", GUESSES)
                found = tokens&.read("code.#{why}", sent, store:)
                nonce, digest = found&.data&.split(":", 2)
                [nonce, digest] if found&.user == name && digest
            end
        end
    end
end
