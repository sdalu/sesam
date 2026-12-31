# frozen_string_literal: true

require "minitest/mock"

require "json_store_support"

# The lapsed sessions of a JsonStore go in one write of its document,
# whatever their number, and none is written where none lapsed.
class JsonStoreSweepTest < Minitest::Test
    include JsonStoreSupport

    NOW = Time.at(1_800_000_000).freeze

    def setup
        super
        now = NOW.to_i * 1000
        { "a" => now - 1, "b" => now, "c" => now + 1 }.each do |id, at|
            @store.insert(:user_sessions, { id:, user: "u", expires_at: at })
        end
        @users = Sesam::Users.new(@store)
    end

    def test_all_in_one_write
        told = gone = 0
        first = writes { gone = swept { told += 1 } }
        assert_equal [1, 2, 1], [first, gone, told]
        assert_equal(["c"], @store.all(:user_sessions).map { it[:id] })
        again = writes { gone = swept { told += 1 } }
        assert_equal [0, 0, 1], [again, gone, told]
    end

    private

    def swept(&) = @users.sessions_lapsed!(now: NOW, &)

    # How many times the block writes the document, each a new file.
    def writes(&)
        real = Sesam::JsonStore::Disk.method(:write)
        count = 0
        counted = lambda do |*given|
            count += 1
            real.call(*given)
        end
        Sesam::JsonStore::Disk.stub(:write, counted, &)
        count
    end
end
