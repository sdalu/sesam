# frozen_string_literal: true

require "json"

module Sesam
    module Web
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

        # How the routes answer where the application declares nothing
        # (`set :sesam_replies, Module`): JSON, { data } on success,
        # { error, field, code, values } on a refusal, both sent as
        # application/json rather than Sinatra's text/html default.
        # Never a helper of the application's: a method of its own
        # named `answer` is its own, and renders nothing of sesam's.
        # A declared module's methods run as the application (its
        # content_type, status); what it leaves out is rendered here.
        module Replies
            # Where a request keeps its body once parsed: the body is read
            # once, and every later call (the application's, then sesam's)
            # returns that object.
            BODY = "sesam.body"

            # `replies`, the application's declared module, checked: a
            # Module rendering only what sesam renders (a method of
            # another name would be a renderer never called).
            def self.declared(replies)
                unless replies.is_a?(Module)
                    raise Sesam::Error, "sesam: sesam_replies is a Module, " \
                                        "not a #{replies.class}"
                end
                stray = replies.instance_methods(false) -
                        instance_methods(false)
                return replies if stray.empty?
                raise Sesam::Error, "sesam: sesam_replies renders " \
                                    "#{instance_methods(false).join(", ")}" \
                                    ", not #{stray.join(", ")}"
            end

            def answer(data)
                content_type :json
                JSON.generate({ data: })
            end

            # What a Refused answers (Sesam::Web.registered): the
            # English, the field, and the code and values ({} for none) a
            # page translates by.
            def refusal(failed)
                content_type :json
                status failed.status
                JSON.generate({ error: failed.message, field: failed.field,
                                code: failed.code, values: failed.values })
            end

            # The request's JSON object, {} for none: [object], or [nil,
            # status, Message] for its refusal. A body is JSON, said so
            # (415 else): a page elsewhere can make a browser post
            # text/plain, or a body of no type at all, without a
            # preflight, application/json only after one no foreign
            # origin passes. A request saying no type is taken only with
            # nothing in it (curl -X POST); an empty body said to be
            # something else is refused too: a form posted empty is
            # still a form.
            def self.body_of(request)
                text = request.body.read.to_s
                unless request.media_type == "application/json" ||
                       typeless_empty?(request, text)
                    return [nil, 415, Message.new(code: :body_not_said_json)]
                end
                json_object(text)
            end

            # Nothing said and nothing sent: Rack may have read a typeless
            # body as a form already, which its length still tells.
            def self.typeless_empty?(request, text)
                request.media_type.nil? && text.empty? &&
                    request.content_length.to_i.zero?
            end

            def self.json_object(text)
                return [{}] if text.strip.empty?
                body = JSON.parse(text)
                return [body] if body.is_a?(Hash)
                [nil, 422, Message.new(code: :body_not_object)]
            rescue JSON::ParserError
                [nil, 422, Message.new(code: :body_not_json)]
            end
        end

        # What the application is told, where it says nothing: nothing.
        module Hooks
            # A user's way in changed, in `store`'s transaction: a password
            # set, a passkey registered or removed, an invitation spent.
            def sesam_changed(_name, _store) = nil

            # After it, or after a one-shot link spent: the kind, one of
            # :password_set, :passkey_added (registered),
            # :passkey_removed, :totp_added (an app enrolled),
            # :totp_removed, :link_spent (a one-shot link of `name`'s).
            def sesam_notify(_name, _kind) = nil

            # What a sign-in of `name` by `first` (password, passkey)
            # asks besides, among `usable` (the proofs offered they can
            # give, Settings#proofs): any one of those returned
            # completes it, in their order; none, a session at once. By
            # default, after a password, whatever they can give that is
            # asked by default (Proof#default?, not a mailed code): what
            # a user set up is asked for.
            def sesam_second_by(_name, first, usable)
                return [] unless first == Proofs::Password.kind
                usable.select { Proofs[it].default?(:second) }
            end

            # What confirms a change of `name`'s (sesam_confirm! not
            # told), among `usable` (what they can give, "fresh" a recent
            # sign-in of their own): any one of those returned. `purpose`
            # is the change's (:password_set, :passkey_added,
            # :passkey_removed, :totp_added, :totp_removed; nil for the
            # application's own). By default, an app's removal asks the
            # app alone where it can be given (a lost device is an
            # administrator's invitation): the password, which a guesser
            # may hold, must not take off the second proof. Otherwise
            # what they can give that is asked by default
            # (Proof#default?, not a mailed code) and that a body carries
            # (Proof#field, not a fresh sign-in), but an app where their
            # password can be asked instead; a fresh sign-in only where
            # nothing else remains.
            def sesam_confirm_by(_name, usable, purpose)
                totp = Proofs::Totp.kind
                if purpose == :totp_removed && usable.include?(totp)
                    return [totp]
                end
                asked = usable.select { Proofs[it].default?(:confirm) }
                proved = asked.select { Proofs[it].field(:confirm) }
                if proved.include?(Proofs::Password.kind)
                    proved -= [Proofs::Totp.kind]
                end
                proved.empty? ? asked : proved
            end

            # A code for `name` (`why`: :second, :confirm) handed over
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

            # A link asked for: whether `name` can be handed one at all
            # (an address known); false keeps no invitation for them.
            # Called after the answer, off the request's thread
            # (RecoveryRoutes), as sesam_named, sesam_recovery_asked
            # and sesam_send_invitation are: what they need of the
            # request is read from it, never from a thread-local.
            def sesam_reachable?(_name) = false

            # A link asked for: hand `token`'s invitation to `name`
            # (mail it), once it is kept. A failure raised here is said
            # by its class, never its message; the invitation lapses.
            def sesam_send_invitation(_name, _token) = nil

            # A link asked for and handed to `name`, in the invitation's
            # transaction in `store` (an audit row, the caller's).
            def sesam_recovery_asked(_name, _store) = nil
        end
    end
end
