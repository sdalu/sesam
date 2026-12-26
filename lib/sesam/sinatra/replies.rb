# frozen_string_literal: true

require "json"

module Sesam
    module Sinatra
        # A refusal decided by a route, raised rather than halted: an
        # exception rolls back the transaction it crosses (an invitation
        # stays open), where Sinatra's halt, a throw, would commit it.
        # A Sinatra::Error, whose http_status Sinatra takes for the
        # answer's: any other exception is a server error to it, dumped
        # on the server's output and, in development, answered with its
        # exception page instead of the refusal.
        # What it says is a Message: its code and values for a page that
        # translates, its message the English.
        class Refused < ::Sinatra::Error
            attr_reader :status, :said, :field

            def initialize(status, said, field = nil)
                unless said.is_a?(Message)
                    raise TypeError, "a refusal says a Sesam::Message, " \
                                     "not a #{said.class}"
                end
                super(said.to_s)
                @status = status
                @said   = said
                @field  = field&.to_s
            end

            def http_status = @status
            def code = @said.code
            def values = @said.values
        end

        # How sesam's routes refuse, whatever the application's `refuse`
        # is: the Message made here, checked against MESSAGES, then handed
        # to it. Not an application's to replace.
        module Refusing
            def sesam_refuse(status, code, field = nil, **values)
                refuse(status, Message.new(code:, values:), field)
            end
        end

        # How the routes answer where the application says nothing: JSON,
        # { data } on success, { error, field, code, values } on a
        # refusal, both sent as application/json rather than Sinatra's
        # text/html default.
        module Replies
            # What a body may be said to be: JSON, or nothing said (curl
            # -X POST, a body left empty).
            JSON_SAID = [nil, "application/json"].freeze

            def answer(data)
                content_type :json
                JSON.generate({ data: })
            end

            # Every refusal sesam makes: `said`, a Message. Raises, so that
            # the transaction it crosses rolls back.
            def refuse(status, said, field = nil)
                raise Refused.new(status, said, field)
            end

            # What a Refused answers (Sesam::Sinatra.registered): the
            # English, the field, and the code and values ({} for none) a
            # page translates by.
            def refusal(failed)
                content_type :json
                status failed.status
                JSON.generate({ error: failed.message, field: failed.field,
                                code: failed.code, values: failed.values })
            end

            # The request's JSON object, {} for none; a body is JSON, said
            # so (415 else): a page elsewhere can make a browser post
            # text/plain without a preflight, application/json only after
            # one no foreign origin passes. An empty body said to be
            # something else is refused too: a form posted empty is still
            # a form.
            def parsed_body
                unless JSON_SAID.include?(request.media_type)
                    sesam_refuse(415, :body_not_said_json, "body")
                end
                text = request.body.read.to_s
                return {} if text.strip.empty?
                body = JSON.parse(text)
                return body if body.is_a?(Hash)
                sesam_refuse(422, :body_not_object, "body")
            rescue JSON::ParserError
                sesam_refuse(422, :body_not_json, "body")
            end
        end

        # What the application is told, where it says nothing: nothing.
        module Hooks
            # A user's way in changed, in `store`'s transaction: a password
            # set, a passkey registered or removed, an invitation spent.
            def sesam_changed(_name, _store) = nil

            # After it, or after a one-shot link spent: the kind, one of
            # :password (set), :passkey (registered), :passkey_removed,
            # :totp (an app enrolled), :totp_removed, :link (a one-shot
            # link of `name`'s spent).
            def sesam_notify(_name, _kind) = nil

            # What a sign-in of `name` by `first` (password, passkey)
            # asks besides, among `usable` (the proofs offered they can
            # give, Settings#proofs): any one of those returned
            # completes it, in their order; none, a session at once. By
            # default, after a password, whatever they can give but a
            # mailed code: what a user set up is asked for.
            def sesam_second(_name, first, usable)
                first == "password" ? usable - ["code"] : []
            end

            # What confirms a change of `name`'s (sesam_confirm! not
            # told), among `usable` (what they can give, "fresh" a recent
            # sign-in of their own): any one of those returned. By
            # default what they can give but a mailed code, and but an
            # app where their password can be asked instead; a fresh
            # sign-in only where nothing else remains.
            def sesam_confirm_by(_name, usable)
                proved = usable - %w[code fresh]
                proved -= ["totp"] if proved.include?("password")
                proved.empty? ? usable - ["code"] : proved
            end

            # A code for `name` (`why`: :sign_in, :confirm) handed over
            # (mailed, as the application keeps their address): true
            # once it is. By default none is (nil): a code is offered
            # only where the application sends it.
            def sesam_send_code(_name, _code, _why) = nil

            # What GET /session and an invitation's check say of `name`
            # besides (nil for no user).
            def sesam_profile(_name) = {}

            # The user an email address (or another name for them) is,
            # for a link asked for (recovery); nil for none.
            def sesam_named(_text) = nil

            # A link asked for: hand `token`'s invitation to `name`;
            # whether it reached them (false: no invitation is kept).
            # Called after the answer, off the request's thread (Recovery),
            # as sesam_asked is: what they need of the request is read
            # from it, never from a thread-local.
            def sesam_reached?(_name, _token) = false

            # A link asked for and handed to `name`, in the invitation's
            # transaction in `store` (an audit row, the caller's).
            def sesam_asked(_name, _store) = nil
        end
    end
end
