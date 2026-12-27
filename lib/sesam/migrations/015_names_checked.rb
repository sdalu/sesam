# frozen_string_literal: true

# A store holding a user whose name #add would refuse now (not ASCII,
# or outside Users::NAME: names sesam once let in) is refused, each
# such name said, before anything is written: a lookup by name_key and
# the throttle would not agree on them. Those users are renamed, then
# the migration runs again. Otherwise it changes nothing; going back
# neither.
Sequel.migration do
    up do
        Sesam::Users.misnamed!(self[:users].select_map(:name))
    end

    down do
        nil
    end
end
