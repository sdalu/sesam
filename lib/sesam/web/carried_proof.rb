# frozen_string_literal: true

module Sesam
    module Web
        # A confirmation (Proof::Proved) carried in a token's data from
        # the first call of a change made in two (a passkey's
        # registration, an app's enrolment) to the second, whose Change
        # records it (Change#proved): its kind and its moment to the
        # millisecond, before what the token carries besides.
        module CarriedProof
            # `data` carried with `proved` before it.
            def self.wrap(proved, data)
                "#{proved.kind}:#{Stamp.ms(proved.at)}:#{data}"
            end

            # The proof `text` carries (#wrap) and the data after it.
            def self.unwrap(text)
                kind, ms, data = text.split(":", 3)
                [Proof::Proved.new(kind:, at: Stamp.time(Integer(ms))), data]
            end
        end
    end
end
