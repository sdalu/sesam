# frozen_string_literal: true

require "web_support"

# A request is served with the Settings the application was bound with
# (Bind's mark), read once: a :sesam setting answering otherwise on a
# later read (a block, a method of the application's) serves no
# Settings that Sesam::Web.bind did not check.
class BindMarkHeldTest < Minitest::Test
    include WebSupport

    # Bound where passwords sign no one in, then answering, but to the
    # bind check, Settings where they do: a password is still refused.
    def test_a_request_is_served_with_the_bound_settings
        @given = { sign_in: %w[passkey] }
        users.password!("alice", PASSWORD)
        Sesam::Web.bind(app)
        shifting(app, settings)
        post("https://#{HOST}/session/password",
             JSON.generate({ name: "alice", password: PASSWORD }),
             from(WAN, "CONTENT_TYPE" => "application/json"))
        assert_refusal 404, "password_off"
    end

    private

    # `klass`'s :sesam answering its bound Settings to Bind.bound! and
    # `other` to any other read.
    def shifting(klass, other)
        bound = klass.sesam
        klass.define_singleton_method(:sesam) do
            checking = caller_locations.any? { it.label.end_with?("bound!") }
            checking ? bound : other
        end
    end
end
