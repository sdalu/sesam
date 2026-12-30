# frozen_string_literal: true

module Sesam
    # Who a proof verified: the user's name as stored, their generations
    # (Users::Gens) as read where it verified, how (Session.how?) and when
    # (a Time). A session or a token given after carries those
    # generations, never ones read again: a reset meanwhile ends what
    # the proof gave rather than passing it on.
    Identity = Data.define(:name, :gens, :how, :at) do
        # The identity a user's row (a Hash of the users table) says.
        def self.of(row, how:, at: Time.now)
            gens = Users::Gens.new(sessions: row[:sessions_gen],
                                   given: row[:given_gen],
                                   ways: row[:ways_gen])
            new(name: row[:name], gens:, how:, at:)
        end

        # .of, nil for no row or a user locked (Users#lock!): what every
        # way in reads, so that none lets one in.
        def self.admitted(row, **) = (of(row, **) if row && !row[:locked_at])

        # The same user, said another way (a second proof added).
        def as(how) = with(how:)
    end
end
