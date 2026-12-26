# frozen_string_literal: true

require "securerandom"

module Sesam
    module Sinatra
        # A code sent by mail (or any way the application has), where
        # it offers one (Settings#proofs "code") and names it
        # (sesam_second, sesam_confirm_by): sesam makes it, the
        # application hands it over (Hooks#sesam_send_code), and the
        # caller gives it back with the `sent` token that names it.
        # Signed, not stored: the token carries the code's keyed digest,
        # never the code, so its holder cannot work it out, and serves
        # once, for one purpose: a sign-in's code confirms nothing.
        module MailedCodes
            # How long a code lasts, in seconds.
            LASTS = 600

            # Guesses a code takes before it closes, and codes sent a
            # name a window.
            GUESSES = 5
            SENDS = 3

            DIGITS = 6

            def self.registered(app)
                app.helpers Helpers
                app.post("/session/second/code") { second_code }
                app.post("/session/confirm/code") { confirm_code }
            end

            # What the routes above call.
            module Helpers
                # A code for the pending sign-in, sent: 202 `sent`.
                def second_code
                    name, _first, kinds = sesam_pending!
                    sesam_second_kind!(kinds, "code")
                    sesam_code_sent!(name, :sign_in)
                end

                # A code to confirm the caller (sesam_confirm!), sent.
                def confirm_code
                    name = named!
                    sesam_refuse(404, :code_off) unless
                        sesam.proofs.include?("code")
                    sesam_code_sent!(name, :confirm)
                end

                private

                # A new code for `name`, `why` (:sign_in, :confirm),
                # handed to the application; 202 with its `sent` token.
                # 429 past SENDS a window; 422 code_not_sent where the
                # application could not.
                def sesam_code_sent!(name, why)
                    sesam_code_sends!(name, why)
                    code = SecureRandom.random_number(10**DIGITS)
                                       .to_s.rjust(DIGITS, "0")
                    sent = sesam_code_token(name, why, code)
                    unless sesam_send_code(name, code, why)
                        sesam_refuse(422, :code_not_sent)
                    end
                    status(202)
                    answer({ sent: })
                end

                # Counted by name and why: who holds the password spends
                # none of the owner's confirmations' codes.
                def sesam_code_sends!(name, why)
                    key = "send:#{why}:#{name.downcase}"
                    wait = sesam.throttle.retry_in(key, SENDS)
                    too_many!(wait) if wait
                    sesam.throttle.failed!(key)
                end

                def sesam_code_token(name, why, code)
                    tokens = sesam.session.tokens
                    nonce = SecureRandom.urlsafe_base64(12)
                    digest = tokens.digest("code", "#{nonce}:#{code}")
                    data = "#{why}:#{nonce}:#{digest}"
                    tokens.issue("code", name, data:, seconds: LASTS)
                end

                # Whether `code` is the one `sent` names, for `name` and
                # `why`, still open: spent if so. Each wrong one counts
                # against the token, closed past GUESSES.
                def sesam_code_holds?(name, code, sent, why)
                    found = sesam_code_open(name, sent.to_s, why) or
                        return false
                    nonce, digest = found
                    given = sesam.session.tokens.digest("code",
                                                        "#{nonce}:#{code}")
                    if OpenSSL.fixed_length_secure_compare(given, digest)
                        return sesam.tokens.spend!("code:#{sent}")
                    end
                    sesam.throttle.failed!("code:#{sent}")
                    false
                end

                # The nonce and digest `sent` carries, where it is
                # `name`'s, for `why`, and not closed; nil else.
                def sesam_code_open(name, sent, why)
                    return if sesam_code_closed?(sent)
                    found = sesam.session&.tokens&.redeem("code", sent)
                    sesam_code_carried(found, why) if found&.name == name
                end

                # The nonce and digest a code's token carries, made for
                # `why`; nil else.
                def sesam_code_carried(found, why)
                    kind, nonce, digest = found.data.split(":", 3)
                    [nonce, digest] if kind == why.to_s && digest
                end

                # Spent, or guessed at past GUESSES.
                def sesam_code_closed?(sent)
                    sesam.tokens.spent?("code:#{sent}") ||
                        !sesam.throttle.retry_in("code:#{sent}", GUESSES).nil?
                end
            end
        end
    end
end
