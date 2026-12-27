# frozen_string_literal: true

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

        # How the tries of a proof are counted (Web::Limits#bounded):
        # as a sign-in's (keys :sign_in) or a second's (:second); by
        # name alone too (limit :name: only who holds the first proof
        # reaches it) or by the credential asking (:credential, a
        # confirmation's); what a right one forgets (forgets: among
        # :credential, :sign_in, :second); and what a wrong one is
        # refused with (a Message code).
        Bound = Data.define(:keys, :limit, :forgets, :refusal)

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

        # Whether `user` can give it, read in `store`.
        def usable?(_user, _store) = true

        # The proof `body` gives of `user` in `role` (Proved), checked
        # through `context` (the web's side of it: Web::ProofContext),
        # spending what it holds once in the store `context` holds;
        # false for none.
        def holds?(_user, _body, _role, _context) = false

        # What #checked answers for a kind whose check is cheap: nothing
        # checked yet, all of it left to #spent!.
        Deferred = Data.define(:user, :body, :role)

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

        # How its tries in `role` are counted (Bound).
        def bound(role)
            if role == :second
                return Bound.new(keys: :second, limit: :name,
                                 forgets: %i[second], refusal: :second_refused)
            end
            Bound.new(keys: :second, limit: :credential,
                      forgets: %i[credential sign_in second],
                      refusal: :second_refused)
        end

        # What `invite` (an Invite) spent does to its user's proof of
        # this kind in `store`, as `settings` say for that invitation's
        # kind (Settings#drops?): nothing unless said.
        def reset(_invite, _store, _settings) = nil

        private

        def proved = Proved.new(kind:, at: Time.now)
    end
end
