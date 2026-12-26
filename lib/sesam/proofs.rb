# frozen_string_literal: true

require "sesam/proof"
require "sesam/proofs/password"
require "sesam/proofs/passkey"
require "sesam/proofs/totp"
require "sesam/proofs/code"
require "sesam/proofs/fresh"

module Sesam
    # The proof registry: every kind sesam knows (ALL, in its order),
    # and, made from what an application offers besides the ways in
    # (Settings `proofs`), the kinds offered, in the order given, which
    # is what Settings#proofs answers. A new kind is one file in
    # sesam/proofs and one entry in ALL.
    class Proofs
        include Enumerable

        # Every kind, in order.
        ALL = [Password, Passkey, Totp, Code, Fresh].freeze

        # The hows (Proofs.hows), from the kinds playing first and second.
        firsts = ALL.select { it.plays?(:first) }.map(&:kind)
        seconds = ALL.select { it.plays?(:second) }.map(&:kind)
        HOWS = (firsts + firsts.product(seconds).filter_map do |first, second|
            "#{first}+#{second}" unless first == second
        end).freeze

        # The kinds offered, each a Proof.
        def initialize(given)
            kinds = Array(given).map(&:to_s).uniq
            unknown = kinds - Proofs.offerable
            unless unknown.empty?
                raise ArgumentError, "proofs: among " \
                                     "#{Proofs.offerable.join(", ")}, not " \
                                     "#{unknown.join(", ")}"
            end
            @proofs = kinds.map { Proofs.kind(it).new.freeze }.freeze
            freeze
        end

        def each(&) = @proofs.each(&)

        def empty? = @proofs.empty?

        # The kinds offered, as text.
        def kinds = @proofs.map(&:kind)

        def offers?(kind) = kinds.include?(kind.to_s)

        # The proof `kind` is (ALL), nil for none.
        def self.[](kind) = kind(kind)&.new

        # The class of `kind` (ALL); nil for none.
        def self.kind(kind) = ALL.find { it.kind == kind.to_s }

        # The kinds an application may offer: those playing a second
        # proof, each ending in a session.
        def self.offerable = ALL.select { it.plays?(:second) }.map(&:kind)

        # What a session given by its user's own proof may say it was
        # given by (Session): a first proof alone, or followed by a
        # second of another kind ("password+totp").
        def self.hows = HOWS
    end
end
