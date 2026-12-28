# frozen_string_literal: true

require "role_lists"

# The role lists (api_keys, sign_in, second, confirm_only), each as
# given, nothing derived from what objects are given: each list's
# shape and the kinds it may name (Proof::ROLES), refused when made
# (Settings::Error naming the setting).
class RoleListsTest < Minitest::Test
    include RoleLists

    def test_the_lists_are_none_unless_given
        made = Sesam::Settings.new(store: STORE, api_keys: true)
        assert_equal [[], [], [], []],
                     [made.sign_in, made.second, made.confirm_only,
                      made.confirms]
        refute Sesam::Settings::DEFAULTS[:api_keys]
    end

    # In the order given, frozen; what confirms is whatever they name.
    def test_the_lists_keep_their_order
        made = settings(sign_in: %w[passkey password], passkey: PASSKEY,
                        second: %w[totp], confirm_only: %w[code], totp: TOTP)
        assert_equal %w[passkey password], made.sign_in
        assert_equal %w[passkey password totp code], made.confirms
        assert [made.sign_in, made.second, made.confirm_only,
                made.confirms].all?(&:frozen?)
    end

    def test_accept_and_proofs_are_no_settings
        %i[accept proofs].each do |gone|
            error = assert_raises(Sesam::Settings::Error) do
                settings(gone => %w[password])
            end
            assert_equal "not a setting: #{gone}", error.message
        end
    end

    def test_api_keys_is_true_or_false
        ["yes", nil, 1].each { refused(:api_keys, api_keys: it) }
    end

    def test_a_list_is_an_array_of_strings
        ["password", nil, %i[password], ["password", 1]].each do |bad|
            refused(:sign_in, sign_in: bad)
        end
        refused(:second, second: "totp")
        refused(:confirm_only, confirm_only: :totp)
    end

    def test_a_kind_is_named_once
        error = refused(:sign_in, sign_in: %w[password password])
        assert_match(/password twice/, error.message)
    end

    # The refusal names every kind a list may not hold, and the kinds
    # it may.
    def test_an_unknown_kind_is_refused
        refused(:sign_in, sign_in: %w[pin])
        refused(:second, second: %w[sms])
        refused(:confirm_only, confirm_only: %w[sms])
        error = refused(:sign_in, sign_in: %w[pin sms])
        assert_match(/, not pin, sms\z/, error.message)
    end

    # Each list names the kinds playing its role (Proof::ROLES).
    def test_a_kind_plays_its_list_s_role
        refused(:sign_in, sign_in: %w[totp])
        refused(:sign_in, sign_in: %w[code])
        refused(:second, second: %w[password])
    end

    # A key is no proof kind, and a fresh sign-in the session's own.
    def test_fresh_and_key_are_never_named
        %i[sign_in second confirm_only].each do |list|
            %w[fresh key].each { refused(list, list => [it]) }
        end
    end

    def test_a_password_confirms_where_it_signs_in_alone
        refused(:confirm_only, confirm_only: %w[password])
    end
end
