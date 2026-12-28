# frozen_string_literal: true

require "web_support"

# What the application asks is bounded by the settings: a kind
# sesam_second_by returns that `second` does not name, or one that
# sesam_confirm_by returns or sesam_confirm!'s `by:` names that no list
# names (and is no fresh sign-in), is a programming error
# (Sesam::Error naming the hook and the kind), even beside kinds that
# are named. A kind named that the user cannot give is dropped, and
# all of them dropped is answered as a confirmation unavailable (a
# fresh sign-in too, where a password can be given).
class HookKindsBoundedTest < Minitest::Test
    include WebSupport

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def app
        @app ||= super.tap do |built|
            built.post("/own/by") do
                body = sesam_body
                sesam_confirm!(body, by: body["by"])
                sesam_answer({})
            end
        end
    end

    def test_a_second_kind_not_named_raises
        @given = { second: %w[code] }
        asked_second(%w[code totp])
        error = assert_raises(Sesam::Error) { password_given }
        assert_match(/sesam_second_by.*totp/, error.message)
    end

    def test_a_second_kind_named_and_unusable_is_dropped
        @given = { second: %w[passkey totp], totp: TOTP }
        asked_second(%w[passkey totp])
        Sesam::Totps.new(@store).enrol("alice",
                                       TOTP.seal("alice", TOTP.generate))
        assert_equal 202, password_given
        assert_equal %w[totp], reply.dig("data", "second")
    end

    def test_second_kinds_all_unusable_are_unavailable
        @given = { second: %w[passkey] }
        asked_second(%w[passkey])
        assert_equal 403, password_given
        assert_equal "second_unavailable", reply["code"]
    end

    def test_a_confirming_kind_not_named_raises
        signed_in_as_alice
        app.define_method(:sesam_confirm_by) { |*| %w[password totp] }
        error = assert_raises(Sesam::Error) do
            call(:post, "/confirm", { current: PASSWORD })
        end
        assert_match(/sesam_confirm_by.*totp/, error.message)
    end

    def test_a_by_not_named_raises
        signed_in_as_alice
        error = assert_raises(Sesam::Error) do
            call(:post, "/own/by", { current: PASSWORD,
                                     by: %w[password totp] })
        end
        assert_match(/by:.*totp/, error.message)
    end

    def test_a_confirming_kind_named_and_unusable_is_dropped
        @given = { second: %w[totp], totp: TOTP }
        signed_in_as_alice
        app.define_method(:sesam_confirm_by) { |*| %w[totp password] }
        assert_equal 200, call(:post, "/confirm", { current: PASSWORD })
        assert_equal 403, call(:post, "/own/by", { current: PASSWORD,
                                                   by: %w[totp] })
        assert_equal "confirmation_unavailable", reply["code"]
        assert_equal 403, call(:post, "/own/by", { by: %w[fresh] })
        assert_equal "confirmation_unavailable", reply["code"]
    end

    private

    def asked_second(kinds)
        users.password!("alice", PASSWORD)
        app.define_method(:sesam_second_by) { |*| kinds }
    end

    def password_given
        call(:post, "/session/password", { name: "alice", password: PASSWORD })
    end
end
