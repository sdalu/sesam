# frozen_string_literal: true

require "web_support"

# A right proof at a confirmation forgets the credential's failures:
# only its owner can give one, so a slip before it locks nothing.
class ConfirmForgetsTest < Minitest::Test
    include WebSupport

    def test_a_right_password_forgets_the_credential_s_failures
        signed_in_as_alice
        2.times do
            4.times { confirm("not the password") }
            assert_equal 200, confirm(PASSWORD)
        end
    end

    private

    def confirm(current) = call(:post, "/confirm", { current: })
end
