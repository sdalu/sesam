# frozen_string_literal: true

require "sesam/opaque"

module Sesam
    # A kind of proof a user gives (Proofs::ALL): its name (KIND, what
    # a session's `how` says) and the roles it plays (ROLES): a first
    # proof signing in, a second one after it, or one confirming a
    # change. Each kind is a subclass, one file in sesam/proofs, saying
    # what it is, where a body carries it, how its tries are bounded and
    # what proves it; the web layer reads these, naming no kind.
    class Proof
        # The roles a proof may play.
        ROLES = %i[first second confirm].freeze

        # A proof held: its kind, and when.
        Proved = Data.define(:kind, :at)

        # How the tries of a proof of `kind` are counted (Web::Limits#
        # bounded): by name and address as a sign-in's (keys :sign_in),
        # a second's (:second) or a confirmation's of that kind
        # (:confirm); by name alone too (limit :name: only who holds the
        # first proof reaches it) or by the credential asking and the
        # kind (:credential, a confirmation's); what a right one forgets
        # (forgets: among :credential and :confirm, its kind's counts
        # there, :sign_in, :second); and what a wrong one is refused
        # with (a Message code).
        Bound = Data.define(:kind, :keys, :limit, :forgets, :refusal)

        def self.kind = self::KIND

        def self.roles = self::ROLES

        def self.plays?(role) = roles.include?(role)

        def kind = self.class.kind

        def roles = self.class.roles

        def plays?(role) = self.class.plays?(role)

        # What this kind wants of `settings` (a Settings being made)
        # that is not there, as the refusal says it; nil for nothing.
        def wants(_settings) = nil

        # Where a body carries this proof in `role`; nil where none
        # does (a fresh sign-in is the session's).
        def field(_role) = nil

        # What else of the body it is read with.
        def extras(_role) = []

        # Whether it is asked in `role` where the application does not
        # say (Web::Hooks).
        def default?(_role) = true

        # Whether `user` can give it in `role`, read in `store`, under
        # `settings`.
        def usable?(_user, _store, _role, _settings) = true

        # The web's side of it (the prover): the name of the Web Part
        # (Web::ProofContext#prover) whose routes ask it (a challenge,
        # a code sent) and that checks and spends what proves it; nil
        # for a kind with none (a fresh sign-in is the session's).
        def prover = nil

        # The token purposes it waits on between two calls (Tokens::
        # PURPOSES): rows of the name, the longest a token lasts and the
        # generations bound; none unless said.
        def purposes = []

        # The Message code a route of its prover is refused with (404)
        # where it is not offered; nil for none.
        def off = nil

        # Whether it is a way in (a kind Settings#sign_in may name): the
        # field a refusal names where it alone is asked.
        def way_in? = false

        # Whether a sign-in by it asks a second proof by default
        # (Hooks#second_by).
        def asks_second? = false

        # Whether, at a confirmation by default (Hooks#confirm_by),
        # it gives way to a kind preferred to it (#preferred?) that can
        # be asked instead.
        def gives_way? = false

        # Whether, at a confirmation by default, it is asked instead of
        # a kind giving way (#gives_way?), where both can be given: a
        # way in does not make a kind preferred (#way_in?).
        def preferred? = false

        # Whether `change`, a change's kind (one taking it off), is
        # confirmed by default by it alone where it can be given
        # (Hooks#confirm_by).
        def confirms_alone?(_change) = false

        # The proof `body` gives of `user` in `role` (Proved), checked
        # through `context` (the web's side of it: Web::ProofContext,
        # which gives the prover),
        # spending what it holds once in the store `context` holds;
        # false for none.
        def holds?(_user, _body, _role, _context) = false

        # What #checked answers for a kind whose check is cheap: nothing
        # checked yet, all of it left to #spent!. Opaque: the body it
        # holds is the caller's whole submission (a password, a code, a
        # token), which no dump of it, nor of a value holding it, shows.
        Deferred = Data.define(:user, :body, :role) { include Opaque }

        # #holds? in two, for a change: what the proof `body` gives of
        # `user` in `role` holds, checked before any transaction and
        # writing nothing, so that a costly check (a KDF, a signature)
        # holds no write lock; nil for a wrong one. By default the check
        # is deferred whole to #spent!.
        def checked(user, body, role, _context)
            Deferred.new(user:, body:, role:)
        end

        # What #checked held, spent inside the change's guarded
        # transaction (`store`, through `context`): Proved, nil where it
        # was spent or moved meanwhile, or (deferred) does not hold.
        def spent!(checked, _store, context)
            checked.then { holds?(it.user, it.body, it.role, context) }
        end

        # What a refusal of this proof in `role`, given of `user`,
        # spends on its own once the change it would have confirmed
        # rolled back (through `context`, as #holds?): what must not be
        # tried again (a passkey's ceremony); nothing unless said.
        def refused(_user, _role, _context) = nil

        # Whether spending `invite` (an Invite) asks this proof besides
        # the token, as `settings` say for that invitation (InviteSecond):
        # one kept by the reset that a mailbox alone must not pass over.
        def guards_invitation?(_invite, _settings) = false

        # Where a body carries it at an invitation's spend
        # (InviteSecond): where a second step's does unless said.
        def invitation_field = field(:second)

        # The proof `body` gives of `user` at an invitation's spend,
        # checked through `context` as a second step's is (#holds?)
        # unless said.
        def holds_invitation?(user, body, context)
            holds?(user, body, :second, context)
        end

        # What its refusal at an invitation's spend spends alone, once
        # the spend rolled back, as a second step's does (#refused)
        # unless said.
        def refused_invitation(user, context) = refused(user, :second, context)

        # How its tries in `role` are counted (Bound). At a confirmation
        # they are its kind's own, never the sign-in's second step's: a
        # slip there must not lock the owner's next sign-in. A right one
        # forgets its own kind's counts only: it proves nothing of a
        # password, nor of another kind.
        def bound(role)
            if role == :second
                return Bound.new(kind:, keys: :second, limit: :name,
                                 forgets: %i[second], refusal: :second_refused)
            end
            Bound.new(kind:, keys: :confirm, limit: :credential,
                      forgets: %i[credential confirm], refusal: :second_refused)
        end

        # What `invite` (an Invite) spent does to its user's proof of
        # this kind in `store`, as `settings` say for that invitation's
        # issuer (Settings#drops?): nothing unless said. It runs in the
        # Change of the invitation spent, whose guard renews the user's
        # ways: a kind writes there guarded (Users#new).
        def reset(_invite, _store, _settings) = nil

        private

        def proved = Proved.new(kind:, at: Time.now)

        # The prover of this kind (#prover), the request's, through
        # `context`.
        def prover_in(context) = context.prover(self)
    end
end
