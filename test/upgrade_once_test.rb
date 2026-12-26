# frozen_string_literal: true

require "json"

require "json_store_support"

# A document of an older format is upgraded once, as a database is
# migrated once: written back at the first read, so what the upgrade
# draws at random (generations, enrolment ids) is drawn one time.
class UpgradeOnceTest < Minitest::Test
    include JsonStoreSupport

    def setup
        super
        doc = Sesam::JsonStore::Disk.empty.merge(sesam: 5)
        doc.delete(:spent)
        doc[:users] = [{ name: "alice", created_at: 0, sessions_since: 0,
                         given_since: 0, password: nil }]
        doc[:totps] = [{ user: "alice", secret: "s", last_step: 0,
                         created_at: 0 }]
        File.write(@path, JSON.generate(doc))
        @users = Sesam::Users.new(@store)
    end

    def test_generations_are_the_same_at_each_read
        assert_equal @users.gens("alice"), @users.gens("alice"),
                     "generations drawn anew at a read"
    end

    def test_an_enrolment_id_is_the_same_at_each_read
        assert_equal @store.first(:totps)[:id], @store.first(:totps)[:id],
                     "enrolment id drawn anew at a read"
    end

    def test_a_token_issued_between_two_reads_reads_back
        tokens = Sesam::Tokens.new("s" * 40)
        token = tokens.issue("second", "alice", store: @store)
        refute_nil tokens.read("second", token, store: @store),
                   "token unread after an upgrade"
    end

    def test_the_file_is_at_the_current_format_after_one_read
        @store.count(:users)
        assert_equal Sesam::JsonStore::Disk::FORMAT,
                     JSON.parse(File.read(@path))["sesam"],
                     "upgrade not written back"
    end
end
