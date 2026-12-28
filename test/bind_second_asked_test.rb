# frozen_string_literal: true

require "web_support"

# A second step is asked by second_by, whose default asks one
# only after a first proof that asks it (Proof#asks_second?: a
# password): where no sign_in kind does, `second` is asked of nobody
# unless the application's own hook asks it, and the Endpoint
# refuses it without one.
class BindSecondAskedTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def test_a_second_no_sign_in_asks_is_refused_without_its_asker
        failed = assert_raises(Sesam::Web::BindError) do
            endpoint(%w[passkey], Sesam::Web::Hooks.new)
        end
        assert_match(/second \(totp\).*no second_by/, failed.message)
    end

    def test_an_own_asker_asks_it
        hooks = Class.new(Sesam::Web::Hooks) do
            def second_by(_ctx, _, _, usable) = usable
        end
        assert_kind_of Sesam::Web::Endpoint, endpoint(%w[passkey], hooks.new)
    end

    def test_after_a_password_the_default_asks_it
        assert_kind_of Sesam::Web::Endpoint,
                       endpoint(%w[password], Sesam::Web::Hooks.new,
                                passkey: nil)
    end

    private

    # An Endpoint signing in by `sign_in` and asking an app second.
    def endpoint(sign_in, hooks, **)
        sesam = settings(sign_in:, second: %w[totp], totp: TOTP, **)
        Sesam::Web::Endpoint.new(settings: sesam, hooks:)
    end
end
