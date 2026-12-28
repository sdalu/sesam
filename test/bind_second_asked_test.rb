# frozen_string_literal: true

require "web_support"

# A second step is asked by sesam_second_by, whose default asks one
# only after a first proof that asks it (Proof#asks_second?: a
# password): where no sign_in kind does, `second` is asked of nobody
# unless the application's own hook asks it, and Sesam::Web.bind
# refuses it without one.
class BindSecondAskedTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def test_a_second_no_sign_in_asks_is_refused_without_its_asker
        failed = assert_raises(Sesam::Web::BindError) do
            Sesam::Web.bind(built(%w[passkey]))
        end
        assert_match(/second \(totp\).*no sesam_second_by/, failed.message)
    end

    def test_an_own_asker_asks_it
        app = built(%w[passkey])
        app.define_method(:sesam_second_by) { |_, _, usable| usable }
        assert_same app, Sesam::Web.bind(app)
    end

    def test_after_a_password_the_default_asks_it
        app = built(%w[password], passkey: nil)
        assert_same app, Sesam::Web.bind(app)
    end

    private

    # An application registering sesam, signing in by `sign_in` and
    # asking an app second, unbound.
    def built(sign_in, **)
        sesam = settings(sign_in:, second: %w[totp], totp: TOTP, **)
        Class.new(Sinatra::Base) do
            register Sesam::Web
            set :sesam, sesam
        end
    end
end
