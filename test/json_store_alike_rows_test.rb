# frozen_string_literal: true

require "json_store_support"

# Rows alike in every value, which a nil key allows (Store::KEYS), are
# as many rows to a change of many: each changed, each deleted, each
# counted, another left as it was.
class JsonStoreAlikeRowsTest < Minitest::Test
    include JsonStoreSupport

    OTHER = { digest: "other", expires_at: 9 }.freeze

    def setup
        super
        @json = Sesam::JsonStore.new(@path)
        2.times { @json.insert(:spent, { digest: nil, expires_at: 1 }) }
        @json.insert(:spent, OTHER)
    end

    def test_each_is_changed
        assert_equal 2, @json.update(:spent, { expires_at: 2 }, digest: nil)
        moments = @json.all(:spent).map { it[:expires_at] }
        assert_equal [2, 2, 9], moments
    end

    def test_each_is_deleted
        assert_equal 2, @json.delete(:spent, digest: nil)
        assert_equal [OTHER], @json.all(:spent)
    end

    def test_each_below_a_bound_is_deleted
        assert_equal 2, @json.delete_before(:spent, :expires_at, 2)
        assert_equal [OTHER], @json.all(:spent)
    end
end
