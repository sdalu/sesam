# frozen_string_literal: true

module Sesam
    module Web
        # A change of a user's way in or of their sessions (all ended),
        # or of what the application guards by sesam_confirm!'s block
        # or sesam_spend!'s change:, as sesam_changed is handed it: the
        # user's name as kept (`name`: Users#named, never a body's
        # spelling), what the change is (`purpose`: the kind
        # sesam_notify is told; the application's own as
        # sesam_confirm! or sesam_spend!'s change: is given it, nil
        # where it gives none), the
        # proofs that confirmed it (Proof::Proved, as Confirm checks
        # them), the caller (`client`, nil on a route open to all) and
        # the user's generations (`gens`): the caller's, as their
        # credential was checked, where the change is their own, else
        # as read here.
        #
        # #commit is one transaction: the guard first, renewing the
        # user's ways generation where it is still the one read, then
        # the block (the proofs' spends and the change itself), then
        # sesam_changed; the notice of its purpose (sesam_notify) is
        # delivered once it is kept. The guard's write takes the user's
        # row on every store, so two changes of one user run in turn, and
        # the second, its generation gone, is refused rather than kept
        # over the first; so is a change of an account replaced or reset
        # since the caller proved it, its generations no longer theirs.
        # A change of the caller's own kept, the request holds their
        # generations as read back from their row at its end
        # (Request#renewed!), so that a second change in it is guarded
        # against what the first left, whatever its block renewed; one
        # that ended the caller's credential (their sessions ended, the
        # user removed) leaves them as the gate now finds them.
        class Change
            # The kinds sesam itself tells sesam_notify: its routes'
            # changes and a one-shot link spent.
            KINDS = %i[password_set passkey_added passkey_removed totp_added
                       totp_removed sessions_ended link_spent].freeze

            # The values a notice carries (#tell): none that a later
            # write could change after the commit.
            PLAIN = [String, Integer, Symbol, NilClass, TrueClass,
                     FalseClass].freeze

            # An application's own purpose, as .applications! marks it
            # for a Change to take: Change's alone, so that nothing else
            # marks a purpose.
            Own = Data.define(:purpose)
            private_constant :Own

            # `purpose` as an application's own change may carry it
            # (sesam_confirm!, sesam_spend!'s change:), marked so (Own),
            # nil for none: nil, or a Symbol that is none of sesam's
            # (KINDS), so that its change never passes as one of
            # sesam's to sesam_confirm_by, sesam_changed or
            # sesam_notify; ArgumentError else, said as `by` (the
            # helper given it) takes it.
            def self.applications!(purpose, by: "sesam_confirm!")
                said = case purpose
                       when *KINDS then "is sesam's own"
                       when nil then return
                       when Symbol then return Own.new(purpose)
                       else "is not a Symbol"
                       end
                raise ArgumentError,
                      "#{by}: purpose #{purpose.inspect} #{said}"
            end

            # The Symbol a change carries for `purpose`: the
            # application's own where marked (Own) and still none of
            # KINDS (.applications!), so that no caller makes a kind of
            # sesam's pass as an application's; else nil or one of
            # KINDS, so that a route of sesam's naming a kind the list
            # lacks fails at once rather than passing as an
            # application's; ArgumentError else.
            def self.purposed!(purpose)
                if purpose.is_a?(Own)
                    return applications!(purpose.purpose, by: "Change").purpose
                end
                return purpose if purpose.nil? || KINDS.include?(purpose)
                raise ArgumentError,
                      "Change: purpose #{purpose.inspect} is no kind of " \
                      "sesam's (KINDS)"
            end

            attr_reader :name, :purpose, :proofs, :client

            # `purpose` one of KINDS, nil, or the application's marked
            # (.purposed!).
            def initialize(request, name, purpose = nil)
                @request = request
                @purpose = Change.purposed!(purpose)
                @client = request.caller
                @proofs = []
                @name, @gens = own(name) || read(request, name)
            end

            # `data` merged into what the change's notice tells, a later
            # key winning (Request#tell): Symbol keys, so that a hook
            # declaring its keywords is handed them, and plain values only
            # (PLAIN), kept as a frozen copy, so that what is told is what
            # the change left; TypeError else, which every store's
            # transaction raises as itself.
            def tell(**data)
                data.each { |key, value| plain!(key, value) }
                copy = data.transform_values { it.is_a?(String) ? -it : it }
                @told = told.merge(copy).freeze
            end

            # What the change's notice tells besides its name and kind.
            def told = @told || {}

            # The proofs' kinds, as a session's `how` says them.
            def how = @proofs.map(&:kind).join(" ")

            # `proof` (Proof::Proved) among those confirming the change.
            def proved(proof) = @proofs << proof

            # The block's value, given the store, in the change's
            # transaction; 409 change_conflict where the user's ways
            # changed since they were read (or the user is gone), 409
            # change_refused where the application rolled it back
            # (store.rollback! in sesam_changed): nothing is said done
            # that was not kept.
            def commit(&)
                kept = @request.changing do |store|
                    store.transaction { [run(store, &), left(store)] }
                end
                @request.refuse(409, :change_refused) unless kept
                @request.renewed!(@name, kept.last)
                kept.first
            end

            private

            # `key` a Symbol and `value` plain (#tell); TypeError else.
            def plain!(key, value)
                unless key.is_a?(Symbol)
                    raise TypeError, "sesam_tell: #{key.inspect}: a key " \
                                     "is a Symbol, not #{key.class}"
                end
                return if PLAIN.any? { value.is_a?(it) }
                raise TypeError, "sesam_tell: #{key}: #{value.class} " \
                                 "is not a plain value"
            end

            # The caller's user and generations, where `name` is theirs.
            def own(name)
                return unless @client&.gens && @client.user == name
                [@client.user, @client.gens]
            end

            # `name` as kept and their generations, read now.
            def read(request, name)
                request.with_users do |users|
                    kept = users.named(name)
                    [kept || name.to_s, kept && users.gens(kept)]
                end
            end

            # A change with a purpose (sesam's, or the application's
            # given to sesam_confirm! or sesam_spend!'s change:)
            # withdraws the user's recovery links with it (#withdraw).
            # Its notice is queued for the commit (Request#notice!), in
            # the store held: a store that is a lock is taken once.
            def run(store)
                guard!(store)
                result = @request.holding(self, @name, @gens) { yield store }
                withdraw(store) if @purpose
                @request.hook(:sesam_changed, self, store)
                notice(store) if @purpose
                result
            end

            # The user's generations as the change left them, read from
            # their row at its end (nil for a user it removed): a block
            # may renew one itself (Users#password!, #end_sessions!).
            def left(store) = @request.settings.users_in(store).gens(@name)

            # The user's recovery links withdrawn (Users#recovery_withdrawn!):
            # one mailed before must not undo what was just set. A block
            # that removed the user (Users#remove) took them with the
            # user: there is none left to withdraw.
            def withdraw(store)
                users = @request.settings.users_in(store)
                users.recovery_withdrawn!(@name) if users.exists?(@name)
            end

            # The notice of the change's purpose, delivered once `store`
            # keeps it, the user's name and what the block told (#tell)
            # all it carries: one the block removed is told too, the
            # change being kept and its purpose the application's word.
            def notice(store)
                data = told
                store.after_commit do
                    @request.notice!(@name, @purpose, **data)
                end
            end

            # The ways generation renewed where the user's generations
            # are all still the ones held; a refusal, which rolls the
            # transaction back, else.
            def guard!(store)
                @ways = Store.random_id
                taken = @gens && store.update(:users, { ways_gen: @ways },
                                              **held)
                @request.refuse(409, :change_conflict) unless taken == 1
            end

            # The user's row as the change holds it.
            def held
                { name: @name, sessions_gen: @gens.sessions,
                  given_gen: @gens.given, ways_gen: @gens.ways }
            end
        end
    end
end
