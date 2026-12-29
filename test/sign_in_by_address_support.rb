# frozen_string_literal: true

require "delegate"

require "web_support"

# A password sign-in taking, besides a login, what the application
# knows a user by (Settings#sign_in_named?): alice and bruno with
# passwords, alice known by an address, @asked what the hook was asked.
module SignInByAddressSupport
    include WebSupport

    MAIL  = "alice@example.org"
    WRONG = "not that password"

    def setup
        super
        @given = { sign_in_named: true }
        @asked = asked = []
        @known = known = { MAIL => "alice" }
        %w[alice bruno].each { users.password!(it, PASSWORD) }
        knowing { |_ctx, text| (asked << text) && known[text.downcase] }
    end

    private

    # The hook `named`, the block: the application's class made with it,
    # since the setting is refused without.
    def knowing(&)
        app = TestApp.build(settings(**@given), @told, @profiles)
        app.test_hooks.define_method(:named, &)
        @app = WebSupport.bind(app)
    end

    def sign_in(name, password = PASSWORD, peer: WAN)
        call(:post, "/session/password", { name:, password: }, peer:)
    end

    def wrong(name, times = 5, peer: WAN)
        Array.new(times) { sign_in(name, WRONG, peer:) }
    end

    # What a refusal tells: its status, its code and its headers.
    def told = [last_response.status, reply, last_response.headers.to_h]
end
