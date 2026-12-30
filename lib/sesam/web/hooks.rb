# frozen_string_literal: true

module Sesam
    module Web
        # What the application is told, and asked, of its users: an
        # object of its own, shared by every request (the Endpoint
        # freezes it), `class MailHooks < Sesam::Web::Hooks` built with
        # the application's own data (MailHooks.new(emails:)). Each hook
        # is a public method of this class's, and takes the request's
        # Context first (ctx: its Rack request, the Settings, its Api);
        # what the subclass leaves alone answers as here, where it says
        # nothing: nothing. A public method of the subclass's that is no
        # hook is refused at boot (Endpoint: a hook misspelt); its own
        # helpers are private. No hook is called at boot.
        class Hooks
            # A user's way in changed, in `store`'s transaction: a password
            # set, a passkey registered or removed, an invitation spent,
            # every session ended (DELETE /sessions);
            # handed the Change (its name, kind, proofs, how, client),
            # what an audit row records.
            def changed(_ctx, _change, _store) = nil

            # After it, or after a one-shot link spent: the kind, one of
            # sesam's (Change::KINDS); or the application's own, as
            # confirm!'s block or spend!'s kind: is given it (Api), with
            # what its block told (tell) as keywords; sesam's own kinds
            # tell none. One of the application's takes `**` (Endpoint),
            # so that what a route tells never fails it on a worker.
            def notify(_ctx, _name, _kind, **) = nil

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
            def second_by(_ctx, _name, first, usable)
                return [] unless Proofs[first]&.asks_second?
                usable.select { Proofs[it].default?(:second) }
            end

            # What confirms a change of `name`'s (confirm! not told),
            # among `usable` (what they can give, "fresh" a recent
            # sign-in of their own, never empty: a caller who can give
            # nothing is not asked of): any one of those returned (a kind
            # no list names, and no "fresh", raises; one they cannot
            # give is dropped: Confirm#confirmation). `kind` is
            # the change's: one of the routes' kinds (Change::KINDS but
            # :link_spent, which no confirmation asks), the application's
            # own as confirm! is given it, nil for none. By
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
            def confirm_by(_ctx, _name, usable, kind)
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
            def send_code(_ctx, _name, _code, _why) = nil

            # What `password` is of `name`'s, where sesam keeps none
            # (Settings#passwords_asked?: a directory does): :right,
            # :wrong, or :unavailable where that cannot be said now, which
            # is refused (503 password_unavailable) and counts no failure;
            # any other answer raises. Asked inline, at each password
            # sign-in and confirmation, no store held: it bounds its own
            # time. `name` is a user's, or, at a sign-in, a text that is
            # nobody's, as whoever typed it wrote it: escaped before a
            # directory reads it. Neither is ever logged. By default
            # :unavailable: nobody signs in by a password.
            def check_password(_ctx, _name, _password) = :unavailable

            # What GET /session and an invitation's check say of the user
            # `name` besides, naming none of sesam's keys in either
            # (SessionRoutes::OWN). Not asked for a LAN address no user
            # has.
            def profile(_ctx, _name) = {}

            # The user an email address (or another name for them) is,
            # nil for none: for a link asked for (recovery), after the
            # answer; and with sign_in_named, for a password sign-in,
            # inline and for every one, a login's too. There it decides
            # whose password is checked: an exact match, of an address
            # its user proved theirs, one user's at most, in the same
            # time found or not, and never logged, since a password may
            # be typed there. Raising, it fails every sign-in.
            def named(_ctx, _text) = nil

            # A link asked for: whether `name` can be handed one at all
            # (an address known); false keeps no invitation for them.
            # Called after the answer, off the request's thread
            # (RecoveryRoutes), as named, recovery_asked and
            # send_invitation are: what they need of the request is
            # read from their Context, never from a thread-local.
            def reachable?(_ctx, _name) = false

            # A link asked for: hand `token`'s invitation to `name`
            # (mail it), once it is kept: true once it is. Any other
            # result, a failure raised here, or the outbox's timeout
            # cutting it, is said by its class, never its value or
            # message, and withdraws the invitation. By default none is
            # handed (nil): a link is kept only where the application
            # sends it.
            def send_invitation(_ctx, _name, _token) = nil

            # A link asked for and handed to `name`, in the invitation's
            # transaction in `store` (an audit row, the caller's).
            def recovery_asked(_ctx, _name, _store) = nil

            # The hooks, by name.
            NAMES = instance_methods(false).freeze
        end
    end
end
