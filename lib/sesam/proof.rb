# frozen_string_literal: true

module Sesam
    # A kind of proof a user gives (Proofs::ALL): its name (KIND, what
    # a session's `how` says) and the roles it plays (ROLES): a first
    # proof signing in, a second one after it, or one confirming a
    # change. Each kind is a subclass, one file in sesam/proofs, saying
    # what it is and what it wants; nothing else names a kind.
    class Proof
        # The roles a proof may play.
        ROLES = %i[first second confirm].freeze

        def self.kind = self::KIND

        def self.roles = self::ROLES

        def self.plays?(role) = roles.include?(role)

        def kind = self.class.kind

        def roles = self.class.roles

        def plays?(role) = self.class.plays?(role)

        # What this kind wants of `settings` (a Settings being made)
        # that is not there, as the refusal says it; nil for nothing.
        def wants(_settings) = nil
    end
end
