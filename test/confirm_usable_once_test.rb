# frozen_string_literal: true

require "web_support"

# What sesam_confirm_by is told the user can give lists each kind once:
# a passkey both accepted and offered is one passkey.
class ConfirmUsableOnceTest < Minitest::Test
    include WebSupport

    def test_a_passkey_accepted_and_offered_is_told_once
        @given = { second: %w[passkey] }
        signed_in_with_a_passkey
        told = []
        app.define_method(:sesam_confirm_by) do |_name, usable, _kind|
            told << usable
            usable
        end
        call(:get, "/session")
        assert_equal [%w[password passkey fresh]], told,
                     "a kind was told twice"
    end

    private

    def signed_in_with_a_passkey
        signed_in_as_alice
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        call(:post, "/passkeys",
             { credential: created(WebAuthn::FakeClient.new(ORIGIN)) })
    end
end
