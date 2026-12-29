# frozen_string_literal: true

require "configurations_support"

# What alice does, under a configuration of docs/configurations.md, who
# lost a password, a device (a passkey or a phone) or both: every way
# back tried, each on a store of its own, and named as the page does.
module LostProofs
    include ConfigurationsSupport

    private

    # The device the configuration takes a proof of: "passkey", "code"
    # (an app's) or nil.
    def device
        return "passkey" if conf.confirms.include?("passkey")
        "code" if conf.confirms.include?("totp")
    end

    def passwords? = conf.sign_in.include?("password")

    # The ways back of who lost `loss`, under `name`.
    def ways_back(name, loss)
        configured(name)
        kept = { "password" => device, "device" => "password" }[loss]
        ways = [signing(name, kept), link(name, kept)].compact
        return ways.join(", or ") if ways.any?
        "an administrator" if invited(name)
    end

    # alice under `name` anew, holding a proof of each kind it takes.
    def holding(name)
        configured(name)
        users.password!("alice", PASSWORD) if passwords?
        case device
        when "passkey" then @client = registered
        when "code" then enrolled
        end
    end

    # The proof kept, where it signs in alone.
    def signing(name, kept)
        holding(name)
        "the #{kept}" if case kept
                         when "password" then signed(PASSWORD) == 200
                         when "passkey" then signed_by_passkey == 200
                         end
    end

    # A link mailed, spent alone or with the device kept.
    def link(name, kept)
        return unless conf.recovery
        return "a link" if linked?(name)
        return if [nil, "password"].include?(kept)
        "a link and the #{kept}" if linked?(name, with: kept)
    end

    def linked?(name, with: nil)
        holding(name)
        call(:post, "/session/recover", { who: MAILBOX })
        spent?(@mailed.last.last.split("#").last, with)
    end

    # An administrator's invitation, spent with no proof: what it sets
    # then signs in alone, the lost device asked no more.
    def invited(name)
        holding(name)
        spent?(users.invite("alice"), nil) &&
            (!passwords? || signed(NEW) == 200)
    end

    # Whether `token` is spent on a new password, or on a new passkey
    # where no password signs in.
    def spent?(token, with)
        return spent_on_passkey?(token) unless passwords?
        proof = { "passkey" => -> { { key: asserted(token) } },
                  "code" => -> { { totp: code } } }[with]&.call
        call(:post, "/session/invite",
             { token:, password: NEW, **proof.to_h }) == 200
    end

    def spent_on_passkey?(token)
        call(:post, "/session/invite/challenge", { token: })
        made = created(WebAuthn::FakeClient.new(ORIGIN))
        call(:post, "/session/invite/passkey",
             { token:, credential: made }) == 201
    end

    def signed(password)
        clear_cookies
        call(:post, "/session/password", { name: "alice", password: })
    end

    def signed_by_passkey
        return unless call(:post, "/session/challenge") == 200
        credential = @client.get(challenge: reply.dig("data", "challenge"),
                                 user_verified: true, user_handle: @handle)
        call(:post, "/session", { credential: })
    end

    def asserted(token)
        call(:post, "/session/invite/key/challenge", { token: })
        @client.get(challenge: reply.dig("data", "challenge"))
    end

    def passkeys = Sesam::Passkeys.new(store)

    # A passkey of alice's, kept as a registration keeps it: its client.
    def registered
        passkey = conf.passkey
        options = passkey.registration_for("alice", passkeys)
        challenge = options.challenge
        @handle = Base64.urlsafe_decode64(options.user.id)
        WebAuthn::FakeClient.new(ORIGIN).tap do |client|
            made = client.create(challenge:, user_verified: true)
            passkey.register!("alice", made, challenge, passkeys, label: nil)
        end
    end

    def enrolled
        @secret = conf.totp.generate
        Sesam::Totps.new(store).enrol("alice", conf.totp.seal("alice", @secret))
    end

    def code = conf.totp.code(@secret, conf.totp.step)
end
