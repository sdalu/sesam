# frozen_string_literal: true

require "web_support"

# Binding an application opens no store: with recovery off it writes
# nothing either, so that booting needs no store and a process starting
# deletes no link another application sharing the store holds.
class BindStoreUntouchedTest < Minitest::Test
    include WebSupport

    # A store that raises on any call made to it.
    UNTOUCHABLE = Class.new(BasicObject) do
        def method_missing(name, *) = ::Kernel.raise("store touched: #{name}")
        def respond_to_missing?(*) = true
    end

    def test_binding_with_recovery_off_writes_nothing
        built = TestApp.build(settings, @told, @profiles)
        @store = UNTOUCHABLE.new
        assert_same built, WebSupport.bind(built)
    end
end
