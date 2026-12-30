# frozen_string_literal: true

require "securerandom"

module Sesam
    class Users
        # A user's API keys (Users): random, shown once, only their
        # SHA-256 digest kept; a caller bearing one is its owner
        # (Credential).
        module Keys
            # `label` in UTF-8, nil for none, bytes not valid in its
            # encoding and control characters taken out, as from a
            # passkey's (Passkey::Label): some stores keep them, others
            # refuse them.
            def self.label(label)
                return nil if label.nil?
                label.to_s.encode("UTF-8", invalid: :replace,
                                           undef: :replace, replace: "")
                     .gsub(/[[:cntrl:]]/, "")
            end

            # A new key for `name`: shown once, never again. Its label is
            # kept as text (.label): a Symbol names a column in SQL.
            def key(name, label: nil, now: Time.now)
                secret = SecureRandom.urlsafe_base64(36)
                label = Keys.label(label)
                @store.transaction do
                    name = held!(name)
                    @store.insert(:user_keys,
                                  { user: name, digest: digest(secret), label:,
                                    created_at: Stamp.ms(now) })
                end
                secret
            end

            def keys_of(name)
                name = found!(name)
                @store.all(:user_keys, order: [:id], user: name).map do |row|
                    Key.new(**Stamp.times(row.slice(*Key.members), :created_at))
                end
            end

            # `name`'s key `id` gone; Error for an id that is no number
            # in decimal (nil too) or none of theirs.
            def unkey(name, id)
                @store.transaction do
                    user = held!(name)
                    number = number_of(id) or
                        raise Error.new(:key_id_malformed, id: id.to_s)
                    gone = @store.delete(:user_keys, user:, id: number)
                    next unless gone.zero?
                    raise Error.new(:key_unknown, name: user, id: id.to_s)
                end
            end

            # Whose key `secret` is, or nil.
            def key_owner(secret)
                return nil if secret.to_s.empty?
                get(:user_keys, :user, digest: digest(secret))
            end

            # The identity (Identity, how "key") of whose key `secret` is,
            # or nil: the key, its owner's row, then the key again, plain
            # reads that take no write lock (the gate's, which writes
            # nothing after them), so that a key whose owner is gone, or
            # was removed and added again meanwhile (taking their keys
            # with them), names no one, and the generations are that
            # row's.
            def key_identity(secret)
                owner = key_owner(secret) or return nil
                row = @store.first(:users, name: owner)
                return nil unless row && key_owner(secret) == owner
                Identity.admitted(row, how: "key")
            end

            private

            # `id` as the number it writes in decimal, nil for none: read
            # as Ruby reads a number, "010" would be another key, 8.
            def number_of(id)
                return id if id.is_a?(Integer)
                Integer(id, 10) if id.to_s.b.match?(/\A\d+\z/)
            end
        end
    end
end
