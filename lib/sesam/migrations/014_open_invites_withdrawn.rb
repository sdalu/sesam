# frozen_string_literal: true

# Every open invitation kept before, not marked as recovery's, is
# withdrawn: a recovery link issued before migration 11 reads as an
# administrator's there, and would pass a reset that keeps a way in
# for recovery's alone. An administrator issues an invitation again.
# A recovery link and an invitation spent or lapsed stay. Going back
# changes nothing: what is withdrawn is not issued again.
Sequel.migration do
    up do
        now = Sesam::Stamp.ms(Time.now)
        Sesam::Schema.deleting(self, :invites) do
            self[:invites].where(recovery: false, used_at: nil)
                          .where { expires_at > now }.delete
        end
    end

    down do
        nil
    end
end
