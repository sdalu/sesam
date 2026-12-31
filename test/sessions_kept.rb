# frozen_string_literal: true

require "web_support"

# Browsers signed in where the application keeps their sessions
# (own_sessions): alice's, here and on her phone.
module SessionsKept
    include WebSupport

    CURRENT = { current: WebSupport::PASSWORD }.freeze
    PHONE = "Phone/1.0"

    def setup
        super
        @given = { own_sessions: true, api_keys: true }
        @here = signed("Desk/2.0")
        @phone = signed(PHONE)
    end

    private

    # `name` signed in from the browser `agent`: its cookie.
    def signed(agent, name = "alice")
        users.password!(name, PASSWORD) unless users.password?(name)
        clear_cookies
        call(:post, "/session/password", { name:, password: PASSWORD },
             "HTTP_USER_AGENT" => agent)
        held
    end

    # The session cookie last set, held by no jar.
    def held
        cookie = last_response["set-cookie"][/__Host-sesam_session=[^;]+/]
        clear_cookies
        { "HTTP_COOKIE" => cookie }
    end

    def list(who)
        clear_cookies
        assert_equal 200, call(:get, "/sessions", **who)
        reply["data"]
    end

    def ended(id, who)
        clear_cookies
        call(:delete, "/sessions/#{id}", CURRENT, **who)
    end

    def secret(who)
        clear_cookies
        call(:get, "/secret", **who)
    end
end
