# frozen_string_literal: true

require "sesam/services"
require "sesam/settings/checks"
require "sesam/settings/limits"
require "sesam/settings/way_checks"

module Sesam
    # What an application tells sesam, in one place: where its users are
    # (`store`, a store or a callable yielding one to its block),
    # its trusted networks (`lan`) and proxies (`proxies`, each a list
    # or Networks), what a caller may present or be asked (`api_keys`,
    # `sign_in`, `second`, `confirm_only`), the cookies' path
    # (`cookie_path`), the Session and Passkey it made, the
    # Throttle counting failures, the names no user may take
    # (`reserved`), and the application's name (`app`), which
    # names the realm of a 401, its sign-in header, and the requests it
    # makes to itself; and the limits each route counts against
    # (`limits`, LIMITS unless given). Frozen once made. What runs
    # while the application serves is held apart (Services): the
    # Throttle counting failures (`throttle`), the day's count of links
    # asked for a name (`recovery_daily`), each one the application may
    # give, shared between its processes, and the `outbox`.
    class Settings
        include Checks
        include LimitChecks
        include WayChecks

        # Each setting but `store`, as it is unless given.
        DEFAULTS = { lan: [], proxies: [], api_keys: false, sign_in: [],
                     second: [], confirm_only: [], cookie_path: "/",
                     session: nil, passkey: nil, throttle: nil,
                     recovery_daily: nil, outbox_timeout: 30, limits: {},
                     reserved: [], app: "sesam", reset_passkeys: "keep",
                     reset_keys: "drop", reset_sessions: "end",
                     recovery: false, recovery_for: 3600,
                     fresh_for: 600, totp: nil,
                     reset_totp: "drop_unless_recovery",
                     reset_password: "drop_unless_recovery" }.freeze

        # What a spent invitation does to a way in its user had
        # (reset_passkeys, reset_keys, reset_totp, reset_password):
        # keep it, drop it, or drop it for an invitation an administrator
        # issued and keep it for a recovery link (Invite#recovery).
        RESETS = %w[keep drop drop_unless_recovery].freeze

        # What a spent invitation does to its user's other sessions
        # (reset_sessions).
        SESSION_RESETS = %w[end keep].freeze

        # What an application's name may be (#app_of).
        # Explicit ranges minding case: see Users::NAME.
        APP = /\A[A-Za-z][A-Za-z0-9-]*\z/

        attr_reader :cookie_path, :session, :passkey,
                    :reset_passkeys, :reset_sessions, :recovery,
                    :recovery_for, :reserved, :app, :access, :fresh_for,
                    :totp, :reset_totp, :reset_keys,
                    :reset_password, :limits

        # The role lists (WayChecks), each frozen Strings in the order
        # given: the kinds signing in (`sign_in`), asked after a first
        # proof (`second`), confirming alone (`confirm_only`); and what
        # confirms a change, whatever any of them names (`confirms`).
        attr_reader :sign_in, :second, :confirm_only, :confirms

        # Whether a Bearer key is a way in.
        def api_keys? = @api_keys

        # given: DEFAULTS' keys; another is refused, as is a value no
        # gate could work with (Checks, WayChecks). throttle: a quarter
        # of an hour's unless given, recovery_daily a day's. passkey and
        # totp: kept only where a list names them.
        def initialize(store:, **given)
            @store = store_of(store)
            set = settings!(given)
            services!(set)
            network!(set)
            ways!(set)
            recovery!(set)
            fresh!(set, given.key?(:fresh_for))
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

        # The store, given to the block.
        def store(&) = @store.call(&)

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

        # Whether `invite` (an Invite) spent drops what the reset
        # setting `key` (RESETS) is about.
        def drops?(key, invite)
            case public_send(key)
            when "drop" then true
            when "drop_unless_recovery" then !invite.recovery
            else false
            end
        end

        private

        # The counters, each checked (Checks#counter_of), with the
        # outbox (Services), whose events end past outbox_timeout
        # seconds, a whole number: one hanging never holds a worker.
        def services!(set)
            @services = Services.new(
                throttle: counter_of(set, :throttle, 900),
                recovery_daily: counter_of(set, :recovery_daily, 86_400),
                outbox_timeout: seconds!(set, :outbox_timeout)
            )
        end

        # Who is where: the LAN, the proxies, the application's name.
        def network!(set)
            @lan     = Networks.of(set[:lan], "lan")
            @proxies = Networks.of(set[:proxies], "proxies")
            @app     = app_of(set[:app])
            @reserved = reserved_of(set[:reserved])
        end

        # The ways in, and what keeps a browser's.
        def ways!(set)
            @session = session_of(set[:session])
            @cookie_path = cookie_path_of(set[:cookie_path])
            lists!(set)
            proofs!(set)
        end

        # A reset's effect on passkeys, API keys and the password
        # (RESETS) and on sessions (SESSION_RESETS), and whether a link
        # may be asked for from the sign-in screen (recovery, true or
        # false), lasting recovery_for seconds, a whole number: a link
        # lasting no time, or a fraction rounded away, would be no link
        # at all.
        def recovery!(set)
            @reset_passkeys = one_of!(set, :reset_passkeys, RESETS)
            @reset_keys = one_of!(set, :reset_keys, RESETS)
            @reset_password = one_of!(set, :reset_password, RESETS)
            @reset_sessions = one_of!(set, :reset_sessions, SESSION_RESETS)
            @recovery = recovery_of(set[:recovery], @sign_in)
            @recovery_for = seconds!(set, :recovery_for)
        end

        # The Passkey and the Totp the kinds named use, what each kind
        # wants besides (Proof#wants), and what a reset by invitation
        # does to a second factor kept apart from the ways in (a TOTP
        # enrolment, RESETS).
        def proofs!(set)
            @passkey = passkey_of(set[:passkey])
            @totp = totp_of(set[:totp])
            code_window!(throttle, @confirms)
            wanted!
            @reset_totp = one_of!(set, :reset_totp, RESETS)
        end

        # How recent a proof must be where there is no password to
        # give (fresh_for, in seconds): setting a first password, a
        # sensitive change (sesam_confirm!), or what an application
        # asks sesam_fresh! for. One given past the session's lifetime
        # is refused: no proof is older than the session holding it,
        # so it would do nothing.
        def fresh!(set, given)
            @fresh_for = seconds!(set, :fresh_for)
            lifetime = @session&.lifetime
            return unless given && lifetime && @fresh_for > lifetime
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
