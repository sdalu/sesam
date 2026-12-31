# frozen_string_literal: true

require "base64"

require "sesam"

module Sesam
    # What an application's users hold already, brought into sesam as it
    # is kept: a password's scrypt hash, an API key's SHA-256 digest,
    # for an application moving its own sign-in to sesam. The users are
    # added first (Users#add), and nothing here is given in clear.
    #
    # Each call may be made again: what is there already is left as it
    # is and answered false, so that an import cut short is run whole
    # again, and never puts back a password its user changed since. A
    # key its user removed since is not known here: it is put back.
    #
    # Asked for apart (`require "sesam/import"`): an application needs it
    # once, or never.
    class Import
        # What cannot be imported, said to whoever runs the import; it
        # never shows the hash nor the digest given.
        class Error < Sesam::Error; end

        # A SHA-256 digest in hexadecimal.
        DIGEST = /\A\h{64}\z/

        # store: as Users takes it (Sesam.store!).
        def initialize(store)
            @store = Sesam.store!(store)
            @users = Users.new(@store)
        end

        # `hash` kept as `name`'s password, true; false where they have
        # one, left as it is. `hash` is as Password.digest writes it,
        # scrypt$N$r$p$SALT$HASH, the cost within Password::BOUNDS, the
        # salt and the 32 bytes in padded base64: Error for any other,
        # which no password would ever match. One cheaper than
        # Password::COST is made again at it by the first sign-in. A
        # change of a way in, as Users#password! is.
        def password(name, hash)
            hash = hash!(hash)
            @store.transaction do
                name = @users.held!(name)
                next false if @users.password?(name)
                @store.update(:users, { password: hash }, name:)
                @users.ways_changed!(name)
                true
            end
        end

        # The key whose SHA-256 is `digest` (hexadecimal) kept as
        # `name`'s, true; false where it is theirs already, left as it
        # is. Error for no digest, and for a key another user holds: a
        # key names one user. `label` and `now` are as Users#key takes
        # them, `now` the moment the key was made.
        def key(name, digest, label: nil, now: Time.now)
            digest = digest!(digest)
            label = Users::Keys.label(label)
            @store.transaction do
                user = @users.held!(name)
                held = @store.first(:user_keys, digest:)
                next mine!(user, held) if held
                @store.insert(:user_keys, { user:, digest:, label:,
                                            created_at: Stamp.ms(now) })
                true
            end
        end

        private

        # False where the key `held` is `name`'s; Error for another's.
        def mine!(name, held)
            return false if held[:user] == name
            raise Error, "key: #{name}'s is #{held[:user]}'s already"
        end

        def hash!(given)
            hash = given.to_s
            salt, kept, = Password.parsed(hash)
            return hash if salt && bytes(salt) && bytes(kept)&.bytesize ==
                                                  Password::LENGTH
            raise Error, "password: not an scrypt hash as sesam keeps one, " \
                         "scrypt$N$r$p$SALT$HASH (Password.digest)"
        end

        # The bytes `text` is the padded base64 of, written as
        # Password.encode writes them; nil for none.
        def bytes(text)
            bytes = Password.decode(text)
            bytes if !bytes.empty? && Password.encode(bytes) == text
        rescue ArgumentError
            nil
        end

        def digest!(given)
            digest = given.to_s
            return digest.downcase if digest.valid_encoding? &&
                                      DIGEST.match?(digest)
            raise Error, "key: not a SHA-256 digest in hexadecimal"
        end
    end
end
