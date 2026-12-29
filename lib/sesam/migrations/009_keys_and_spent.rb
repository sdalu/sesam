# frozen_string_literal: true

require "securerandom"

# What two writers may race for, held as keys: a user's name in lower
# case (`name_key`, unique), one invitation per user, and a table of
# values spent once (their digest, until they lapse). Each user three
# generations, random, never counters (a name removed and added again
# must not take up an old one); each TOTP enrolment an id. Both random
# values are 16 base64url characters, one per row.
#
# Before the key on `invites.user`, a user's several rows become one:
# the newest open one (the only one an invitation's link was meant to
# open), else the newest; the others open nothing, or were withdrawn
# by it. A user's single row is left as it is. Two users whose names
# differ by case alone are refused, before anything changes: which to
# keep is the application's call. A step done already (a run stopped
# half way, where no transaction undoes DDL: MySQL) is not done again,
# and a value filled is not drawn again: a generation drawn anew would
# end every session issued under the first.
Sequel.migration do
    up do
        doubled = self[:users].select_map(:name).group_by(&:downcase)
                              .values.select { it.size > 1 }.flatten
        unless doubled.empty?
            raise Sesam::Error, "users whose names differ by case alone: " \
                                "#{doubled.sort.join(", ")}; rename one"
        end

        gen = -> { SecureRandom.urlsafe_base64(12) }
        create_table?(:spent) do
            String :digest, primary_key: true
            Bignum :expires_at, null: false
        end
        unless indexes(:spent).key?(:spent_expires_at_index)
            alter_table(:spent) { add_index :expires_at }
        end

        missing = %i[name_key sessions_gen given_gen ways_gen] -
                  self[:users].columns!
        alter_table(:users) { missing.each { add_column it, String } }
        self[:users].where(name_key: nil).select_map(:name).each do |name|
            self[:users].where(name:).update(name_key: name.downcase)
        end
        %i[sessions_gen given_gen ways_gen].each do |column|
            self[:users].where(column => nil).select_map(:name).each do |name|
                self[:users].where(name:).update(column => gen.call)
            end
        end
        unless indexes(:users).key?(:users_name_key_index)
            alter_table(:users) { add_index :name_key, unique: true }
        end

        unless self[:totps].columns!.include?(:id)
            alter_table(:totps) { add_column :id, String }
        end
        self[:totps].where(id: nil).select_map(:user).each do |user|
            self[:totps].where(user:).update(id: gen.call)
        end

        now = Sesam::Stamp.ms(Time.now)
        self[:invites].select_map(%i[id user expires_at used_at])
                      .group_by { it[1] }.each_value do |rows|
            kept = rows.select { it[3].nil? && it[2] > now }
                       .max_by(&:first) || rows.max_by(&:first)
            self[:invites].where(id: rows.map(&:first) - [kept[0]]).delete
        end
        unless indexes(:invites).key?(:invites_user_key)
            alter_table(:invites) do
                add_index :user, unique: true, name: :invites_user_key
            end
        end
    end

    down do
        alter_table(:invites) { drop_index :user, name: :invites_user_key }
        alter_table(:totps) { drop_column :id }
        alter_table(:users) do
            drop_index :name_key
            %i[name_key sessions_gen given_gen ways_gen]
                .each { drop_column it }
        end
        drop_table(:spent)
    end
end
