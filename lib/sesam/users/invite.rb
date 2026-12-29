# frozen_string_literal: true

module Sesam
    class Users
        module Invitations
            # An invitation: whose, when, and whether recovery issued
            # it (a link asked for from the sign-in screen) rather than
            # an administrator, which a reset reads (Settings).
            Invite = Data.define(:id, :user, :created_at, :expires_at,
                                 :used_at, :recovery) do
                # The Invite a row of the store is.
                def self.of(row)
                    new(**Stamp.times(row.slice(*members), :created_at,
                                      :expires_at, :used_at))
                end

                # ArgumentError unless `seconds` is a time one may last: a
                # finite number above 0.
                def self.lasting!(seconds)
                    return if seconds.is_a?(Numeric) && seconds.real? &&
                              seconds.finite? && seconds.positive?
                    raise ArgumentError, "seconds: a finite number above " \
                                         "0, not #{seconds.inspect}"
                end

                # Whether an invitation not used, as its row, is open: not
                # lapsed, nor created more than Spent::SKEW ahead of
                # `now`, on a clock set right since, which would keep it
                # open for as long as that clock was off (as a token and
                # a session so issued are refused).
                def self.open?(row, now)
                    row[:expires_at] > Stamp.ms(now) &&
                        row[:created_at] <= Stamp.ms(now + Spent::SKEW)
                end
            end
        end
    end
end
