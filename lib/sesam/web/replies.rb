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
            # `replies`, the application's declared module, checked: a
            # Module, not a Class, which is never included as a
            # renderer is; rendering only what sesam renders
            # (#strays!); each taking the one argument sesam passes
            # (#unable!).
            def self.declared(replies)
                unless replies.instance_of?(Module)
                    raise Sesam::Error, "sesam: sesam_replies is a Module, " \
                                        "not a #{replies.class}"
                end
                strays!(replies)
                unable!(replies)
                replies
            end

            # What a render finds of `replies` (Request#render): its
            # public methods, those of the modules it includes too, but
            # Object's, which no render calls.
            def self.rendered(replies)
                replies.public_instance_methods -
                    Object.public_instance_methods
            end

            # A method of `replies` of a name sesam does not render
            # refused: a renderer never called.
            def self.strays!(replies)
                stray = rendered(replies) - instance_methods(false)
                return if stray.empty?
                raise Sesam::Error, "sesam: sesam_replies renders " \
                                    "#{instance_methods(false).join(", ")}" \
                                    ", not #{stray.join(", ")}"
            end

            # Each renderer of `replies` able to take the one argument
            # sesam renders (Web.takes?), read off its parameters and
            # never called: one that cannot would raise at the first
            # answer rather than at boot.
            def self.unable!(replies)
                unable = rendered(replies).reject do |name|
                    Web.takes?(replies.instance_method(name), 1)
                end
                return if unable.empty?
                raise Sesam::Error, "sesam: sesam_replies' " \
                                    "#{unable.join(", ")} cannot take the " \
                                    "one argument sesam renders"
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
        end

        # What the application is told, where it says nothing: nothing.
        module Hooks
            # A user's way in changed, in `store`'s transaction: a password
            # set, a passkey registered or removed, an invitation spent,
            # every session ended (DELETE /sessions);
            # handed the Change (its name, kind, proofs, how, client),
            # what an audit row records.
            def sesam_changed(_change, _store) = nil

            # After it, or after a one-shot link spent: the kind, one of
            # sesam's (Change::KINDS); or the application's own, as
            # sesam_confirm!'s block or sesam_spend!'s kind: is given it,
            # with what its block told (sesam_tell) as keywords; sesam's
            # own kinds tell none.
            def sesam_notify(_name, _kind, **) = nil

            # What a sign-in of `name` by `first` (password, passkey)
            # asks besides, among `usable` (the kinds asked second they
            # can give, Settings#second), an Array: any one of those
            # returned completes it, in their order; [] for none, a
            # session at once (anything but an Array raises, as does a
            # kind Settings#second does not name; one they cannot
            # give is dropped: SecondRoutes#second_by). By
            # default, after a password (Proof#asks_second?), whatever
            # they can give that is asked by default (Proof#default?, not
            # a mailed code): what a user set up is asked for.
            def sesam_second_by(_name, first, usable)
                return [] unless Proofs[first]&.asks_second?
                usable.select { Proofs[it].default?(:second) }
            end

            # What confirms a change of `name`'s (sesam_confirm! not
            # told), among `usable` (what they can give, "fresh" a recent
            # sign-in of their own): any one of those returned (a kind
            # no list names, and no "fresh", raises; one they cannot
            # give is dropped: Confirm#confirmation). `kind` is
            # the change's: one of the routes' kinds (Change::KINDS but
            # :link_spent, which no confirmation asks), the application's
            # own as sesam_confirm! is given it, nil for none. By
            # default, a change a proof alone confirms
            # (Proof#confirms_alone?: an app's removal, a lost device
            # being an administrator's invitation) asks it alone
            # where it can be given: the password, which a guesser may
            # hold, must not take off the second proof. Otherwise what
            # they can give that is asked by default (Proof#default?, not
            # a mailed code) and that a body carries (Proof#field, not a
            # fresh sign-in), but an app where their password can be
            # asked instead (Proof#gives_way?, Proof#preferred?: a
            # passkey sets no app aside); a fresh sign-in only
            # where nothing else remains (Confirm#confirm_usable); and
            # where none of those can be given, a mailed code, the one
            # kind a body carries that is not asked by default: a code
            # not sent never makes it a fresh sign-in.
            def sesam_confirm_by(_name, usable, kind)
                proofs = usable.map { Proofs[it] }
                own = proofs.find { it.confirms_alone?(kind) }
                return [own.kind] if own
                asked = Hooks.asked_by_default(proofs)
                proved = asked.select { it.field(:confirm) }
                proved.reject!(&:gives_way?) if proved.any?(&:preferred?)
                (proved.empty? ? asked : proved).map(&:kind)
            end

            # Of `proofs`, those a confirmation asks by default
            # (Proof#default?); all of them where none is, which leaves
            # a mailed code, the one kind not asked by default.
            def self.asked_by_default(proofs)
                asked = proofs.select { it.default?(:confirm) }
                asked.empty? ? proofs : asked
            end

            # A code for `name` (`why`: :second, :confirm) handed over
            # (mailed, as the application keeps their address): true
            # once it is, and only true; any other result is a code not
            # sent (422 code_not_sent). By default none is (nil): a code
            # is offered only where the application sends it.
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
            # (mail it), once it is kept: true once it is. Any other
            # result, a failure raised here, or the outbox's timeout
            # cutting it, is said by its class, never its value or
            # message, and withdraws the invitation. By default none is
            # handed (nil): a link is kept only where the application
            # sends it.
            def sesam_send_invitation(_name, _token) = nil

            # A link asked for and handed to `name`, in the invitation's
            # transaction in `store` (an audit row, the caller's).
            def sesam_recovery_asked(_name, _store) = nil
        end
    end
end
