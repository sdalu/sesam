# frozen_string_literal: true

require "web_support"

# A passkey is kept under the id its authenticator attested, in the one
# spelling WebAuthn gives it (base64url, no padding): an answer whose id
# or rawId is any other does not verify, so that no credential is
# registered twice under two spellings, nor under an id made up.
class PasskeyAttestedIdTest < Minitest::Test
    include WebSupport

    # A credential id whose base64url holds both - and _, and is padded.
    ID = "\xFB\xEF\xBE\xFF#{"i" * 12}".b.freeze

    def setup
        super
        signed_in_as_alice
        @id = Base64.urlsafe_encode64(ID, padding: false)
    end

    def test_the_attested_id_is_kept
        assert_equal 201, call(:post, "/passkeys", { credential: made })
        assert_equal [@id], kept
    end

    def test_another_spelling_is_refused
        { padded: Base64.urlsafe_encode64(ID),
          standard: Base64.strict_encode64(ID) }.each do |name, id|
            refused({ "id" => id, "rawId" => id }, name)
        end
    end

    def test_an_id_alone_in_another_spelling_is_refused
        refused({ "id" => "#{@id}==" })
    end

    def test_a_raw_id_alone_in_another_spelling_is_refused
        refused({ "rawId" => "#{@id}==" })
    end

    def test_an_id_made_up_is_refused
        ["chosen by the client", "x" * 15_000].each do |bytes|
            id = Base64.urlsafe_encode64(bytes, padding: false)
            refused({ "id" => id, "rawId" => id }, bytes[0, 20])
        end
    end

    # WebAuthn's most for a credential id, in bytes.
    def test_an_id_of_1023_bytes_is_kept
        long = "i" * 1023
        assert_equal 201, call(:post, "/passkeys", { credential: made(long) })
        assert_equal [Base64.urlsafe_encode64(long, padding: false)], kept
    end

    def test_an_id_past_1023_bytes_is_refused
        call(:post, "/passkeys", { credential: made("i" * 1024) })
        assert_refusal 422, "passkey_not_registered"
        assert_empty kept
    end

    private

    def kept = @store.all(:passkeys).map { it[:id] }

    # An authenticator's answer attesting `id`, to a ceremony of its own.
    def made(id = ID)
        call(:post, "/passkeys/challenge", { current: PASSWORD })
        SecureRandom.stub(:random_bytes, id) do
            created(WebAuthn::FakeClient.new(ORIGIN))
        end
    end

    # The answer with `changes` refused as one that does not verify,
    # nothing kept.
    def refused(changes, message = nil)
        call(:post, "/passkeys", { credential: made.merge(changes) })
        assert_refusal 422, "passkey_not_registered",
                       last_response.status, message
        assert_empty kept, message
    end
end
