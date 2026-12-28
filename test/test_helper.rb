# frozen_string_literal: true

require "fileutils"
require "tmpdir"

require "minitest/autorun"

require "sesam/password"

# scrypt at the shipped cost takes some tens of milliseconds a hash,
# most of the suite's time: the suite hashes at the cheapest cost
# Password::BOUNDS allows, set before sesam loads so that every reader
# of COST (DECOY, a rehash) sees it. The shipped one is kept as
# SHIPPED_COST for the test that pins it; a hash pinned at its own cost
# still checks at that cost.
module Sesam
    module Password
        SHIPPED_COST = COST
        remove_const(:COST)
        COST = { N: BOUNDS[:N].min, r: BOUNDS[:r].min,
                 p: BOUNDS[:p].min }.freeze
    end
end

require "sesam"
require "sesam/sequel"

# The store the suite runs on, named by SESAM_STORE: `sequel` (the
# default) for a migrated SQLite in memory, `json` for a JsonStore in a
# directory removed once the suite has run. Rake runs the suite on each.
module TestStore
    KIND = ENV.fetch("SESAM_STORE", "sequel")
    raise "SESAM_STORE: sequel or json, not #{KIND}" unless
        %w[sequel json].include?(KIND)

    def self.fresh = KIND == "json" ? json : sequel

    # A fresh SQLite in memory, a copy of one migrated once (SQLite's
    # backup): migrating each one would cost a third of the run. A test
    # of the migrations themselves migrates its own database.
    def self.sequel
        db = Sequel.sqlite
        db.synchronize do |into|
            migrated.synchronize do |from|
                copy = SQLite3::Backup.new(into, "main", from, "main")
                copy.step(-1)
                copy.finish
            end
        end
        Sesam::SequelStore.new(db)
    end

    def self.migrated
        @migrated ||= Sequel.sqlite.tap { Sesam.migrate(it) }
    end

    def self.json
        dir = Dir.mktmpdir("sesam-test")
        Minitest.after_run { FileUtils.remove_entry(dir) }
        Sesam::JsonStore.new(File.join(dir, "store.json"))
    end
end

# A refusal asserted whole: its status and the code its reply carries,
# so that two refusals sharing a status are not taken for each other.
# `got` is the status answered, the last response's unless the call
# that made it is passed; the includer has `reply`.
module RefusalAssertion
    def assert_refusal(status, code, got = last_response.status,
                       message = nil)
        assert_equal [status, code], [got, reply["code"]], message
    end
end
