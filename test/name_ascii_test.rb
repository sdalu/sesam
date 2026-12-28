# frozen_string_literal: true

require "test_helper"

# A name is ASCII: a character whose case folds to an ASCII letter
# (U+212A KELVIN SIGN, U+017F LONG S) makes no user's name, finds no
# user, and makes no application's name.
class NameAsciiTest < Minitest::Test
    FOLDING = %W[\u212Aate ro\u017Fe].freeze

    def setup
        @store = TestStore.fresh
        @users = Sesam::Users.new(@store)
        %w[kate rose].each { @users.add(it) }
    end

    def test_a_name_folding_to_ascii_is_malformed
        FOLDING.each do |name|
            error = assert_raises(Sesam::Users::Error, name.dump) do
                Sesam::Users.name!(name)
            end
            assert_equal :user_name_malformed, error.said.code
        end
    end

    def test_a_name_folding_to_ascii_finds_no_user
        FOLDING.each do |name|
            assert_nil @users.named(name), "#{name.dump} found a user"
            refute @users.exists?(name), "#{name.dump} exists"
        end
    end

    def test_a_name_folding_to_ascii_makes_no_application_name
        assert_raises(Sesam::Settings::Error) do
            Sesam::Settings.new(store: ->(&block) { block.call(@store) },
                                api_keys: true, app: "\u212Aiosk")
        end
    end
end
