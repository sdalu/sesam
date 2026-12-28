# frozen_string_literal: true

require "sesam/proof"
require "sesam/proofs/password"
require "sesam/proofs/passkey"
require "sesam/proofs/totp"
require "sesam/proofs/code"
require "sesam/proofs/fresh"

module Sesam
    # The proof registry: every kind sesam knows (ALL, in its order),
    # which the Settings' role lists name (Settings#sign_in, #second,
    # #confirm_only). A new kind is one file in sesam/proofs and one
    # entry in ALL, and its prover on the web (Proof#prover) where a
    # body carries it.
    class Proofs
        # Every kind, in order.
        ALL = [Password, Passkey, Totp, Code, Fresh].freeze

        # The hows (Proofs.hows), from the kinds playing first and second.
        firsts = ALL.select { it.plays?(:first) }.map(&:kind)
        seconds = ALL.select { it.plays?(:second) }.map(&:kind)
        HOWS = (firsts + firsts.product(seconds).filter_map do |first, second|
            "#{first}+#{second}" unless first == second
        end).freeze

        # The proof `kind` is (ALL), nil for none.
        def self.[](kind) = kind(kind)&.new

        # The class of `kind` (ALL); nil for none.
        def self.kind(kind) = ALL.find { it.kind == kind.to_s }

        # The kinds confirming by the session alone (no field: a fresh
        # sign-in), each a Proof.
        def self.of_session
            ALL.map(&:new).select do |proof|
                proof.plays?(:confirm) && proof.field(:confirm).nil?
            end
        end

        # The kind whose prover (Proof#prover) is `name`, a Proof; nil
        # for none.
        def self.proved_by(name) = ALL.map(&:new).find { it.prover == name }

        # The token purposes the kinds wait on (Proof#purposes), in order.
        def self.purposes = ALL.flat_map { it.new.purposes }

        # What a session given by its user's own proof may say it was
        # given by (Session): a first proof alone, or followed by a
        # second of another kind ("password+totp").
        def self.hows = HOWS
    end
end
