# frozen_string_literal: true

module Sesam
    module Web
        # A user's API keys (Users::Keys), where the application lets
        # them keep their own (Settings#own_keys?): listed, made and
        # removed, by a session alone, so that a key left in a script
        # neither reads what others there are nor makes one outliving
        # it. A key lasts past the session that made it, and past every
        # session ended: made and removed confirmed, as a way in is
        # (Confirm#changed!). Without that setting the paths are the
        # application's (Route#there?), which may have a /keys already.
        class KeyRoutes < Part
            ROUTES = [Route.new(:get, "/keys", :keys_read, false, :own_keys?),
                      Route.new(:post, "/keys", :key_add, false, :own_keys?),
                      Route.new(:delete, "/keys/:id", :key_remove, false,
                                :own_keys?)].freeze

            # Never a secret nor its digest.
            def keys_read
                name = sesam_request.session_user!(proof: false)
                answer(with_users { it.keys_of(name) }.map { said(it) })
            end

            # The new key's `secret` is in this answer and in no other.
            def key_add
                sesam_request.session_user!
                label = Label.of(sesam_request.body["label"])
                secret, key = changed!(:key_added) do |users, name|
                    made = users.key(name, label:)
                    [made, users.key_for(made)]
                end
                status(201)
                answer({ **said(key), secret: })
            end

            # Confirmed once the key is found: a change that cannot be
            # made spends no proof.
            def key_remove
                id = params["id"].to_s
                name = sesam_request.session_user!
                key = with_users { key_known!(it, name, id) }
                changed!(:key_removed) do |users, user|
                    users.unkey(user, key_known!(users, user, id).id)
                end
                answer({ removed: key.id })
            end

            private

            # The block's change of `kind` to the caller's keys, given
            # the Users of its store and their name (Confirm#changed!).
            def changed!(kind)
                confirm.changed!(sesam_request.body, kind) do |name, store|
                    yield sesam.users_in(store, guarded: true), name
                end
            end

            def said(key)
                { id: key.id, label: key.label,
                  created_at: key.created_at.xmlschema(3) }
            end

            # `name`'s key whose id is written `id`, as GET /keys gives
            # it; 404 key_unknown for none of theirs, another's said no
            # differently.
            def key_known!(users, name, id)
                users.keys_of(name).find { it.id.to_s == id } ||
                    sesam_request.refuse(404, :key_unknown, "id", name:, id:)
            end
        end
    end
end
