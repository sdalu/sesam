# frozen_string_literal: true

require "test_helper"

# What is no store (Sesam.store!) is refused naming what it lacks of
# one (Sesam::STORE): a store of the application's own written for an
# older sesam is told the calls it is to add. A Sequel database given
# bare is told how it is wrapped (Passkeys' and Users' own tests).
class StoreRefusedTest < Minitest::Test
    # A store of the application's own answering every call of a store
    # but after_rollback, as one written for 0.8.1.
    OLDER = Class.new do
        (Sesam::STORE - [:after_rollback]).each do |call|
            define_method(call) { |*, **| nil }
        end
    end

    def test_a_store_lacking_a_call_is_refused_naming_it
        error = assert_raises(Sesam::Error) { Sesam.store!(OLDER.new) }
        assert_match(/\bafter_rollback\b/, error.message)
        refute_match(/Sequel/, error.message)
    end

    def test_settings_name_what_an_older_store_lacks
        error = assert_raises(Sesam::Settings::Error) do
            Sesam::Settings.new(store: OLDER.new)
        end
        assert_match(/\Astore: not a store: it lacks after_rollback\b/,
                     error.message)
    end

    def test_an_object_lacking_several_names_each
        error = assert_raises(Sesam::Error) { Sesam.store!(Object.new) }
        missing = Sesam::STORE.reject { error.message.include?(it.to_s) }
        assert_empty missing, "a call it lacks left unnamed"
    end
end
