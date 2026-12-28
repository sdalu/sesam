# frozen_string_literal: true

require "web_support"

# A recent sign-in confirms only a user who can give nothing a body
# carries: where a password, a passkey, an app or a mailed code can be
# given, "fresh" is no kind they may confirm by, whatever `by:` or
# sesam_confirm_by names; asked for nothing they may confirm by, they
# are told so (confirmation_unavailable), not to sign in again.
class ConfirmFreshWithheldTest < Minitest::Test
    include WebSupport

    def app
        @app ||= super.tap do |built|
            built.post("/own/by") do
                body = sesam_body
                sesam_confirm!(body, by: body["by"], within: 60)
                sesam_answer({})
            end
        end
    end

    def test_a_password_holder_is_not_confirmed_by_a_sign_in
        signed_in_as_alice
        assert_equal 403, call(:post, "/own/by", { by: %w[fresh] })
        assert_equal ["confirmation_unavailable", {}],
                     reply.values_at("code", "values")
    end

    def test_a_hook_naming_fresh_beside_a_password_is_unavailable
        signed_in_as_alice
        app.define_method(:sesam_confirm_by) { |*| %w[fresh] }
        assert_equal 403, call(:post, "/confirm", {})
        assert_equal "confirmation_unavailable", reply["code"]
    end

    def test_a_code_alone_is_asked_and_a_sign_in_is_not_enough
        @given = { confirm_only: %w[code] }
        recent = held("bruno", ago: 0)
        call(:get, "/session", **recent)
        assert_equal %w[code], reply.dig("data", "confirm")
        assert_equal 403, call(:post, "/confirm", {}, **recent)
        assert_equal ["confirmation_required", { "by" => "code" }],
                     reply.values_at("code", "values")
        assert_equal 403, call(:post, "/own/by", { by: %w[fresh] }, **recent)
        assert_equal "confirmation_unavailable", reply["code"]
    end

    def test_nothing_to_give_and_no_code_confirms_by_a_sign_in
        recent = held("bruno", ago: 0)
        call(:get, "/session", **recent)
        assert_equal %w[fresh], reply.dig("data", "confirm")
        assert_equal 200, call(:post, "/confirm", {}, **recent)
    end

    def test_a_code_not_sent_never_falls_back_to_a_sign_in
        @given = { confirm_only: %w[code] }
        recent = held("bruno", ago: 0)
        assert_equal 422, call(:post, "/session/confirm/code", **recent)
        assert_equal "code_not_sent", reply["code"]
        assert_equal 403, call(:post, "/confirm", {}, **recent)
        assert_equal "confirmation_required", reply["code"]
    end

    private

    # A browser holding only `name`'s session, by passkey, given `ago`
    # seconds ago.
    def held(name, ago:)
        clear_cookies
        value = session.cookie_for(name, "/", how: "passkey",
                                              gens: gens_of(name),
                                              now: Time.now - ago)[:value]
        { "HTTP_COOKIE" => "sesam_session=#{value}" }
    end
end
