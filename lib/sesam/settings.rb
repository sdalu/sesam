# frozen_string_literal: true

require "sesam/services"
require "sesam/settings/checks"
require "sesam/settings/limits"
require "sesam/settings/policies"
require "sesam/settings/way_checks"

module Sesam
    # What an application tells sesam, in one place: where its users are
    # (`store`, a store or a callable yielding one to its block),
    # its trusted networks (`lan`) and proxies (`proxies`, each a list
    # or Networks), what a caller may present or be asked (`api_keys`,
    # `sign_in`, `sign_in_named`, `second`, `confirm_only`), whose
    # its passwords are (`passwords`), whether users keep their own keys
    # (`own_keys`) and see their sessions (`own_sessions`), the cookies'
    # path (`cookie_path`), the Session and Passkey it made, the Throttle
    # counting failures, the names no user may take (`reserved`), and the
    # application's name (`app`), which
    # names the realm of a 401, its sign-in header, and the requests it
    # makes to itself; and the limits each route counts against
    # (`limits`, LIMITS unless given), and what a spent invitation
    # does by who issued it (`invitation`, `recovery`: Policies).
    # Frozen once made. What runs
    # while the application serves is held apart (Services): the
    # Throttle counting failures (`throttle`), the day's count of links
    # asked for a name (`recovery_daily`), each one the application may
    # give, shared between its processes, and the `outbox`.
    class Settings
        include Checks
        include LimitChecks
        include WayChecks
        include Policies

        # Each setting but `store`, as it is unless given.
        DEFAULTS = { lan: [], proxies: [], api_keys: false, sign_in: [],
                     second: [], confirm_only: [], cookie_path: "/",
                     session: nil, passkey: nil, throttle: nil,
                     recovery_daily: nil, outbox_timeout: 30, limits: {},
                     reserved: [], app: "sesam", invitation: nil,
                     recovery: nil, fresh_for: nil, totp: nil,
                     sign_in_named: false, passwords: :kept,
                     own_keys: false, own_sessions: false }.freeze

        # Why one counter is no day's count too: an ask would be counted
        # twice under one key, by the window's limit and by the day's.
        DAILY_SHARED = "recovery_daily: the day's count needs its own " \
                       "counter, not the throttle"

        # What an application's name may be (#app_of).
        # Explicit ranges minding case: see Users::NAME.
        APP = /\A[A-Za-z][A-Za-z0-9-]*\z/

        attr_reader :cookie_path, :session, :passkey, :reserved, :app,
                    :access, :fresh_for, :totp, :limits

        # What a spent invitation does to the account by who issued it
        # (Policies), each a frozen Hash: an administrator's
        # (`invitation`, nil where nothing signs in) and a recovery
        # link's (`recovery`, nil where links are not asked for, its
        # `lasts` the seconds one lasts).
        attr_reader :invitation, :recovery

        # The role lists (WayChecks), each frozen Strings in the order
        # given: the kinds signing in (`sign_in`), asked after a first
        # proof (`second`), confirming alone (`confirm_only`); and what
        # confirms a change, whatever any of them names (`confirms`).
        attr_reader :sign_in, :second, :confirm_only, :confirms

        # given: DEFAULTS' keys; another is refused, as is a value no
        # gate could work with (Checks, WayChecks). throttle: a quarter
        # of an hour's unless given, recovery_daily a day's. passkey and
        # totp: kept only where a list names them.
        def initialize(store:, **given)
            @store = store_of(store)
            set = settings!(given)
            services!(set)
            network!(set, given.key?(:proxies))
            ways!(set)
            policies!(set)
            fresh!(set)
            @access = Access.new(self)
            @limits = limits_of(set[:limits])
            freeze
        end

        # The running services (Services), which the configuration's
        # freezing leaves counting: the counters failures are counted
        # by (`throttle`, `recovery_daily`), and the outbox.
        def throttle = @services.throttle
        def recovery_daily = @services.recovery_daily
        def outbox = @services.outbox

        # The token service (Tokens): the Session's, made from its secret
        # (one secret signs cookies and tokens, each under a key of its
        # own); nil where there is no session.
        def tokens = @session&.tokens

        # The store, given to the block: the block's value, whatever the
        # callable `store:` was given returns. Error where the callable
        # returned without yielding: the block ran nothing, and what the
        # callable returned (its store, say) would pass for its value.
        def store
            yielded = value = nil
            @store.call do |held|
                yielded = true
                value = yield held
            end
            yielded or raise Error, "store: the callable returned without " \
                                    "yielding its store to its block"
            value
        end

        # Users, Passkeys and Totps in `store`; guarded: inside a
        # Web::Change, which renews the ways itself (Users#new).
        def users_in(store, guarded: false)
            Users.new(store, reserved: @reserved, guarded:)
        end

        def passkeys_in(store, guarded: false) = Passkeys.new(store, guarded:)
        def totps_in(store, guarded: false) = Totps.new(store, guarded:)

        # Users, given to the block, in the store.
        def with_users = store { yield users_in(it) }

        def lan?(address) = @lan.include?(address)

        # Whether `address` is a proxy trusted to say whom it forwards.
        def proxy?(address) = @proxies.include?(address)

        # What a 401 carries: WWW-Authenticate, and the header naming the
        # browser's ways in (X-App-Sign-In).
        def realm = %(Bearer realm="#{@app}")
        def sign_in_header = "X-#{@app.capitalize}-Sign-In"

        # The env key the application's own requests carry (set by no
        # HTTP request, a header becoming HTTP_*).
        def internal = Settings.internal(@app)

        # The env key of `app`'s own requests, for what makes them.
        def self.internal(app) = "#{app}.internal"

        private

        # The counters, each checked (Checks#counter_of), with the
        # outbox (Services), whose events end past outbox_timeout
        # seconds, a whole number: one hanging never holds a worker.
        def services!(set)
            throttle = counter_of(set, :throttle, 900)
            daily = counter_of(set, :recovery_daily, 86_400)
            raise Error, DAILY_SHARED if daily.equal?(throttle)
            @services = Services.new(
                throttle:, recovery_daily: daily,
                outbox_timeout: seconds!(set, :outbox_timeout)
            )
        end

        # Who is where: the LAN, the proxies (Checks#proxies_said!), the
        # application's name.
        def network!(set, proxies_given)
            @lan     = networks_of(set, :lan)
            @proxies = networks_of(set, :proxies)
            @app     = app_of(set[:app])
            @reserved = reserved_of(set[:reserved])
            proxies_said!(set, @lan) unless proxies_given
        end

        # set[key] as Networks: a list of networks or Networks, [] for
        # none; nil would read as none where a LAN wants its proxies
        # said.
        def networks_of(set, key)
            given = set[key]
            unless given.is_a?(Array) || given.is_a?(Networks)
                raise Error, "#{key}: a list of networks, [] for none, " \
                             "not #{given.inspect}"
            end
            Networks.of(given, key.to_s)
        end

        # The ways in, and what keeps a browser's.
        def ways!(set)
            @session = session_of(set[:session])
            @cookie_path = cookie_path_of(set[:cookie_path], @session)
            lists!(set)
            proofs!(set)
        end

        # The Passkey and the Totp the kinds named use, and what each
        # kind wants besides (Proof#wants).
        def proofs!(set)
            @passkey = passkey_of(set[:passkey])
            @totp = totp_of(set[:totp])
            code_window!(throttle, @confirms)
            wanted!
        end

        # How recent a proof must be where there is no password to
        # give (fresh_for, in seconds): setting a first password, a
        # sensitive change (Api#confirm!), or what an application
        # asks Api#fresh! for. The application's to say wherever
        # there is a session, no default standing in for it; refused
        # without one, there being no moment for it to bound (nil
        # then). One past the session's lifetime is refused: no proof
        # is older than the session holding it, so it would do nothing.
        def fresh!(set)
            lifetime = @session&.lifetime
            if lifetime.nil?
                return @fresh_for = nil if set[:fresh_for].nil?
                raise Error, "fresh_for: given with no session"
            end
            @fresh_for = seconds!(set, :fresh_for)
            return if @fresh_for <= lifetime
            raise Error, "fresh_for: at most the session's lifetime " \
                         "(#{lifetime})"
        end

        def settings!(given)
            unknown = given.keys - DEFAULTS.keys
            return DEFAULTS.merge(given) if unknown.empty?
            raise Error, "not a setting: #{unknown.join(", ")}"
        end
    end
end
