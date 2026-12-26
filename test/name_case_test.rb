# frozen_string_literal: true

require "web_support"

# A name is one person's whatever case it is typed in: found, signed
# in under the spelling kept, and counted as one when it fails.
class NameCaseTest < Minitest::Test
    include WebSupport

    def test_a_name_is_found_whatever_its_case
        assert_equal "alice", users.named("ALICE")
        assert_nil users.named("carol")
        assert users.exists?("Alice")
    end

    # A database comparing names without case (MySQL's default) finds
    # "alice" for "ALICE": the name given back is still the one kept.
    def test_a_database_comparing_without_case_gives_the_kept_spelling
        caseless = caseless_store
        Sesam::Users.new(caseless).add("alice")
        assert_equal "alice", Sesam::Users.new(caseless).named("ALICE")
    end

    def test_a_key_is_removed_whatever_the_case
        users.key("Alice", label: "script")
        id = users.keys_of("Alice").last.id
        users.unkey("ALICE", id)
        assert_equal [nil], users.keys_of("alice").map(&:label)
    end

    # Signed in as kept: the session names "alice", so her passkeys,
    # keys and audit are hers, not a second "Alice"'s.
    def test_a_sign_in_takes_the_name_as_kept
        users.password!("alice", PASSWORD)
        assert_equal 200, call(:post, "/session/password",
                               { name: "ALICE", password: PASSWORD })
        assert_equal "alice", reply.dig("data", "name")
        assert_equal 200, call(:get, "/secret")
        assert_equal "alice", reply.dig("data", "who")
    end

    # Failures under one name in any case are one name's: five, and
    # it waits.
    def test_failures_are_counted_whatever_the_case
        users.password!("alice", PASSWORD)
        %w[alice Alice ALICE aLice alicE].each do |name|
            call(:post, "/session/password",
                 { name:, password: "wrong password!!" })
        end
        assert_equal 429, call(:post, "/session/password",
                               { name: "alice", password: PASSWORD })
    end

    def test_a_link_is_asked_for_whatever_the_case
        @given = { recovery: true }
        @profiles["alice"] = { email: "alice@example.org" }
        assert_equal 202, call(:post, "/session/recover", { who: "ALICE" })
        request = last_request.env[Sesam::Web::RecoveryRoutes::HANDOVER]
        request.join
        invited = @told.select { it.first == :invited }.map { it[0, 2] }
        assert_equal [[:invited, "alice"]], invited
    end

    private

    # A store whose lookups by name compare without case.
    def caseless_store
        TestStore.fresh.tap do |store|
            def store.count(table, **equal) = super(table, **folded(equal))

            def store.first(table, **equal) = super(table, **folded(equal))

            def store.folded(equal)
                given = equal[:name] or return equal
                kept = all(:users).map { it[:name] }
                                  .find { given.casecmp?(it) }
                kept ? equal.merge(name: kept) : equal
            end
        end
    end
end
