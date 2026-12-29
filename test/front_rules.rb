# frozen_string_literal: true

require "front_contract"

# The Rack middleware a front's application of FrontRules uses, each
# acting on its own paths alone: a 500 of its own for an exception
# reaching it (Rescuing), the application called again past an error
# (Retrying), an exception raised once the application answered
# (Raising), the env passed on as a copy (Copying), and a cache policy
# of its own (Publishing).
module FrontSteps
    # A middleware of the front's, passing `env` to `app`.
    class Step
        def initialize(app)
            @app = app
        end
    end

    # A 500 of its own for an exception that reaches it, its class
    # named in X-Rescued and its message in X-Rescued-Message, the
    # writes its env's Requests hold pending then noted in PENDING
    # (FrontSteps.pending); no body to a HEAD.
    class Rescuing < Step
        PENDING = "test.pending"

        def call(env)
            @app.call(env)
        rescue StandardError => e
            env[PENDING]&.push(FrontSteps.pending(env))
            [500, { "content-type" => "text/plain",
                    "x-rescued" => e.class.name,
                    "x-rescued-message" => e.message },
             env["REQUEST_METHOD"] == "HEAD" ? [] : ["rescued"]]
        end
    end

    # The application called twice on the very env it is given, where
    # the request says X-Repeat, as a middleware calling the stack again
    # does, the second answer the one answered.
    class Repeating < Step
        def call(env)
            return @app.call(env) unless env["HTTP_X_REPEAT"]
            first = @app.call(env)
            first[2].close if first[2].respond_to?(:close)
            @app.call(env)
        end
    end

    # How many writes the Outputs of `env`'s request hold pending, those
    # waiting for a commit among them (Output#pending): every Output
    # joined to its dispatch's record (Dispatched#joined), on every
    # front; nil where no front took the request in.
    def self.pending(env)
        record = env[Sesam::Web::Dispatched::KEY] or return
        record.instance_variable_get(:@outputs).sum(&:pending)
    end

    # /retried/...: the application called again on the same env,
    # marked RETRIED, where its first answer is an error (400 or more)
    # or it raised, as a middleware retrying a request does.
    class Retrying < Step
        RETRIED = "sesam.test.retried"

        def call(env)
            path = env["PATH_INFO"]
            path.start_with?("/retried/") ? retried(env) : @app.call(env)
        end

        def retried(env)
            answer = @app.call(env)
            return answer if answer[0] < 400
            answer[2].close if answer[2].respond_to?(:close)
            again(env)
        rescue StandardError
            again(env)
        end

        def again(env)
            env[RETRIED] = true
            @app.call(env)
        end
    end

    # The answer of /retried/... by `api`, its entry noted (:routed):
    # answered once retried, else signed in, then the block (an
    # exception, a refusal).
    def self.retried(api, env)
        FrontRules.routed(env)
        return api.answer({}) if env[Retrying::RETRIED]
        FrontRules.signed!(api)
        yield
    end

    # POST /rescued/late: an IOError once the application answered,
    # its body closed.
    class Raising < Step
        def call(env)
            answer = @app.call(env)
            return answer unless env["PATH_INFO"] == "/rescued/late"
            answer[2].close if answer[2].respond_to?(:close)
            raise IOError, "past the answer"
        end
    end

    # /copied/...: the env passed on as a copy, as a middleware
    # changing it for the application alone does; POST /copied/body's
    # with a body of its own in place of the one sent, and POST
    # /copied/twice's and /copied/again's twice, each with a body of
    # its own, the second answer the one answered; POST
    # /copied/after's with the env as it came, then a copy of it with a
    # body of its own.
    class Copying < Step
        TWICE = %w[/copied/twice /copied/again].freeze

        def call(env)
            path = env["PATH_INFO"]
            return @app.call(env) unless path.start_with?("/copied/")
            env[FrontRules::REACHED]&.push(:copied)
            return twice(env) if TWICE.include?(path)
            return after(env) if path == "/copied/after"
            return @app.call(env.dup) unless path == "/copied/body"
            @app.call(FrontSteps.input(env, { copied: true }))
        end

        def after(env)
            first = @app.call(env)
            first[2].close if first[2].respond_to?(:close)
            @app.call(FrontSteps.input(env, { call: 2 }))
        end

        def twice(env)
            first = @app.call(FrontSteps.input(env, { call: 1 }))
            first[2].close if first[2].respond_to?(:close)
            @app.call(FrontSteps.input(env, { call: 2 }))
        end
    end

    # GET /kept: the Api the route kept in the env (API) called once
    # the application answered, as a middleware keeping it would.
    class Keeping < Step
        API = "test.kept"

        def call(env)
            answer = @app.call(env)
            env[API]&.user! if env["PATH_INFO"] == "/kept"
            answer
        end
    end

    # POST /swapped/streamed: the application passed a rack.input of its
    # own (SWAPPED) in place of the one sent, restored once it answered,
    # as a middleware handing the application another body for its call
    # alone does.
    class Swapping < Step
        SWAPPED = { "swapped" => true }.freeze

        def call(env)
            return @app.call(env) unless env["PATH_INFO"] == "/swapped/streamed"
            sent = env["rack.input"]
            env["rack.input"] = StringIO.new(JSON.generate(SWAPPED))
            @app.call(env)
        ensure
            env["rack.input"] = sent if sent
        end
    end

    # A streamed body: the body `api` reads as it is read, JSON.
    Streamed = Struct.new(:api) do
        def each = yield JSON.generate(api.body)
    end

    # The answer of POST /swapped/streamed by `api`: the body read, then
    # streamed.
    def self.streamed(api)
        api.body
        [200, {}, Streamed.new(api)]
    end

    # A copy of `env` its body `body` (JSON).
    def self.input(env, body)
        text = JSON.generate(body)
        env.merge("rack.input" => StringIO.new(text),
                  "CONTENT_LENGTH" => text.bytesize.to_s)
    end

    # POST /read/body: the request's body read as sesam reads it
    # (Body.kept), before the application, which a refused body never
    # reaches.
    class Reading < Step
        def call(env)
            if env["PATH_INFO"] == "/read/body"
                Sesam::Web::Body.kept(Rack::Request.new(env))
            end
            @app.call(env)
        end
    end

    # GET /published...: Cache-Control: public set on whatever answers
    # it, noted (:published, FrontRules#call).
    class Publishing < Step
        def call(env)
            status, headers, body = @app.call(env)
            if env["PATH_INFO"].start_with?("/published")
                headers["cache-control"] = "public"
                env[FrontRules::REACHED]&.push(:published)
            end
            [status, headers, body]
        end
    end
end

# What the rules (FrontRules) assert of an answer.
module FrontRuleAsserts
    include FrontCalls

    private

    # What Rescuing notes pending as it rescues (FrontSteps.pending):
    # none.
    def rescued_pending = 0

    # A sign-in tried (FrontRules.signed!) in the last call: a rule
    # asserting none reaches its answer asserts something.
    def assert_tried
        refute_empty FrontRules.signing, "no sign-in was tried"
    end

    # The Cookie of alice's session.
    def alice = { "HTTP_COOKIE" => signed_in[/\A__Host-sesam_session=[^;]*/] }

    # `got` the limit's 429, its Retry-After with it, no other header
    # but its media type and no-store.
    def assert_limited(got)
        assert_equal [429, "too_many_tries"], said(got)
        assert_equal({ "retry-after" => "<v>", **JSON_TYPE, **NO_STORE },
                     shown(got))
    end

    # `got` sesam's refusal `code` (403), with no header but those it
    # owns (none here): its media type and no-store.
    def assert_refused_alone(got, code = "user_required")
        assert_equal [403, code], said(got)
        assert_equal({ **JSON_TYPE, **NO_STORE }, shown(got))
    end

    # `got` Rescuing's 500 for the AnswerError of a request dispatched
    # again, no cookie on it.
    def assert_again(got)
        assert_answer_error got, /was dispatched again/
    end

    # `got` Rescuing's 500 for an AnswerError saying `message`, no
    # cookie on it.
    def assert_answer_error(got, message)
        assert_equal [500, "Sesam::Web::AnswerError", nil],
                     [got.status, got.headers["x-rescued"],
                      got.headers["set-cookie"]]
        assert_match message, got.headers["x-rescued-message"]
    end

    # `got`'s Set-Cookie, a session's values masked; nil if none.
    def cookie(got)
        value = got.headers["set-cookie"]
        value && masked(value)
    end
end

# What a request writes reaches the answer its front's dispatch ends
# with, wherever in the application it wrote (a route, a filter, a
# hook); none reaches an answer an exception replaced, and a refusal
# carries none of the application's: its status, its media type, its
# body, no-store, and the headers it owns alone. Each front's test
# class includes it and builds (#built) an application with these
# routes, its "before step" and "after step" its framework's own
# (Sinatra's filters, Roda's hooks, a middleware behind
# RackMiddleware), the middleware FrontSteps holds used by it
# (Rescuing outside the front's dispatch, the others inside the
# class's stack or behind RackMiddleware):
#
#   POST /refused          its caller signed in (FrontRules.signed!),
#                          then refused (api.user!: the LAN is no user)
#   POST /before/refused   signed in by a before step, then refused
#   GET  /after/refused    refused, then signed in by an after step
#   POST /before/halted    signed in by a before step, which halts 202
#   GET  /before/redirected signed in by a before step, which
#                          redirects to /
#   GET  /copied/secret    refused behind Copying
#   GET  /published        refused behind Publishing
#   POST /rescued/late     signed in and answered, then Raising
#   POST /limited          alice confirming by a wrong password until
#                          the limit refuses her (FrontRules.limited!)
#   POST /before/limited   the same in a before step
#   POST /limited/rescued  the same, the 429 rescued, then refused 403
#                          user_required
#   POST /fronted          signed in, then handed to an application
#                          behind a RackMiddleware of its own, which
#                          notes :inner and refuses (FrontWithin.fronted)
#   POST /fronted/wrapped  the same, the inner front wrapped
#                          (Rack::Lint, Rack::CommonLogger)
#   HEAD /fronted/head     the same, the inner front behind Rack::Head
#   POST /fronted/copied   the same, given a copy of the env (env.merge)
#   GET  /counted          answered, its entry noted (:counted)
#   GET  /after/fronted    the same, then an after step setting
#                          Cache-Control: public and signing in
#   GET  /published/fronted  the same as POST /fronted, behind Publishing
module FrontRules
    include FrontCalls
    include FrontRuleAsserts

    # What api.user! refuses a caller signed in "as" another.
    PROOF = "proof_required"

    # Where a step notes what it did (#call): the test's `reached`.
    REACHED = "test.reached"

    # The answer to `verb` `path` (FrontCalls#call), `reached` in its env
    # for a step to note what it did in, and `pending` for Rescuing; no
    # sign-in tried yet (#tried).
    def call(verb, path, body = nil, **)
        FrontRules.signing.clear
        @pending ||= []
        super(verb, path, body, REACHED => @reached,
                                FrontSteps::Rescuing::PENDING => @pending, **)
    end

    # The sign-ins tried (#signed!) since the last call, one Api each.
    def self.signing = Thread.current[:sesam_test_signing] ||= []

    # `api`'s caller signed in as alice, the try noted (#signing).
    def self.signed!(api)
        signing << api
        api.sign_in("alice", how: "as", by: api.who)
    end

    # How many tries the limit takes at most.
    TRIES = 20

    # `api`'s caller (alice) confirming by a wrong password until the
    # limit refuses her: 429, and its Retry-After, a header the refusal
    # owns; a failure where TRIES pass with none.
    def self.limited!(api)
        TRIES.times do
            api.confirm!({ "current" => "no" })
        rescue Sesam::Web::Refused => e
            raise if e.status == 429
        end
        raise Minitest::Assertion, "no 429 in #{TRIES} wrong passwords"
    end

    # `env`'s route entered, noted (:routed, #call).
    def self.routed(env) = env[REACHED] << :routed

    # The application, Repeating then Rescuing outside its front.
    def app
        @app ||= FrontSteps::Rescuing.new(
            FrontSteps::Repeating.new(built(settings, @reached))
        )
    end

    # The same, the 429 rescued, then another refusal, which owns no
    # header.
    def self.rescued!(api)
        limited!(api)
    rescue Sesam::Web::Refused
        api.refuse(403, :user_required)
    end

    # `api`'s caller signed in, then refused.
    def self.refusing!(api)
        signed!(api)
        api.user!
    end

    def test_a_refusal_carries_no_sign_in_its_route_made_before_it
        assert_refused_alone call("POST", "/refused", {}, peer: LAN), PROOF
        assert_tried
    end

    def test_a_refusal_carries_no_sign_in_a_before_step_made
        assert_refused_alone call("POST", "/before/refused", {}, peer: LAN),
                             PROOF
        assert_tried
    end

    def test_a_refusal_carries_no_sign_in_an_after_step_made_past_it
        assert_refused_alone call("GET", "/after/refused", peer: LAN)
        assert_tried
    end

    # A halt (Sinatra's throw :halt) is a normal end: what was written
    # before it reaches its answer.
    def test_a_before_step_s_halt_keeps_its_sign_in
        got = call("POST", "/before/halted", {}, peer: LAN)
        assert_equal [202, SESSION], [got.status, cookie(got)]
    end

    def test_a_before_step_s_redirect_keeps_its_sign_in
        got = call("GET", "/before/redirected", peer: LAN)
        assert_equal [302, SESSION], [got.status, cookie(got)]
    end

    def test_a_refusal_behind_a_copied_env_is_sesam_s
        assert_refused_alone call("GET", "/copied/secret", peer: LAN)
        assert_equal [:copied], @reached
    end

    # An exception a middleware raises once the application answered
    # replaces that answer: its 500 carries none of its writes.
    def test_a_middleware_s_rescue_past_the_answer_carries_no_write
        got = call("POST", "/rescued/late", {}, peer: LAN)
        assert_equal [500, "rescued", nil], [got.status, got.body, cookie(got)]
        assert_equal [rescued_pending], @pending
        assert_tried
    end

    # A request is dispatched once, through one front: a front within
    # (an application behind a sesam of its own) is an AnswerError
    # before its application runs, no write of the outer one's (its
    # sign-in) on the answer.
    def test_a_front_within_is_an_answer_error
        assert_again call("POST", "/fronted", {}, peer: LAN)
        assert_empty @reached
        assert_tried
    end

    # A refusal raised in the application's own route carries the
    # header it owns.
    def test_a_route_s_refusal_carries_the_header_it_owns
        assert_limited call("POST", "/limited", {}, **alice)
    end

    # So does one raised in a before step, whose writes are taken back.
    def test_a_before_step_s_refusal_carries_the_header_it_owns
        assert_limited call("POST", "/before/limited", {}, **alice)
    end

    # A refusal carries none another one owned: the 429 rescued, the
    # 403 past it has no Retry-After.
    def test_a_refusal_carries_no_header_another_refusal_owned
        got = call("POST", "/limited/rescued", {}, **alice)
        assert_refused_alone got
    end
end

# A front within (FrontRules' POST /fronted...) is an AnswerError on
# every front around it, before its application runs, however the
# request reaches it; included beside FrontRules, whose assertions it
# uses.
module FrontWithin
    include FrontCalls

    # The answer to `env` of an application behind a RackMiddleware of
    # its own, given `settings`, which notes :inner, then refuses
    # (api.user!), wrapped as `path` says (POST /fronted/...), given a
    # copy of `env` for /fronted/copied.
    def self.fronted(env, settings)
        inner = lambda do |given|
            given[FrontRules::REACHED] << :inner
            given.fetch(Sesam::Web::RackMiddleware::API).user!
        end
        front = Sesam::Web::RackMiddleware.new(inner, settings:)
        path = env["PATH_INFO"]
        env = env.merge("PATH_INFO" => "/inner") if path == "/fronted/copied"
        wrapped(front, path).call(env)
    end

    # `front` wrapped as `path` says.
    def self.wrapped(front, path)
        case path
        when "/fronted/wrapped"
            Rack::Lint.new(Rack::CommonLogger.new(front, StringIO.new))
        when "/fronted/head" then Rack::Head.new(front)
        else front
        end
    end

    # Whatever wraps it: a wrapper between the two fronts, a HEAD's.
    def test_a_front_within_a_wrapper_is_an_answer_error
        assert_again call("POST", "/fronted/wrapped", {}, peer: LAN)
        assert_empty @reached
    end

    def test_a_front_within_to_a_head_is_an_answer_error
        got = call("HEAD", "/fronted/head", peer: LAN)
        assert_equal [500, "", "Sesam::Web::AnswerError"],
                     [got.status, got.body, got.headers["x-rescued"]]
        assert_empty @reached
    end

    # Given a copy of the env (env.merge), which shares the record of
    # the request's dispatch.
    def test_a_front_within_given_a_copy_is_an_answer_error
        assert_again call("POST", "/fronted/copied", {}, peer: LAN)
        assert_empty @reached
    end

    # No after step of the outer application's (a cache policy, a
    # sign-in), nor a middleware it uses, makes an answer of it.
    def test_a_front_within_past_an_after_step_is_an_answer_error
        assert_again call("GET", "/after/fronted", peer: LAN)
    end

    def test_a_front_within_under_a_policy_is_an_answer_error
        assert_again call("GET", "/published/fronted", peer: LAN)
    end
end

# One request, one dispatch: a front called again on the env it was
# given (FrontSteps::Repeating, outside it, for a request saying
# X-Repeat) is an AnswerError before anything of the second call runs,
# on one of sesam's routes and on the application's (GET /counted,
# noting :counted).
module FrontOnce
    include FrontCalls

    REPEAT = { "HTTP_X_REPEAT" => "1" }.freeze

    def test_a_sign_in_repeated_on_one_env_is_an_answer_error
        assert_again call("POST", "/session/password",
                          { name: "alice", password: PASSWORD }, **REPEAT)
    end

    def test_a_route_repeated_on_one_env_is_an_answer_error
        assert_again call("GET", "/counted", peer: LAN, **REPEAT)
        assert_equal [:counted], @reached
    end
end

# A refusal made once the route answered, by an after step, on every
# front, its framework's middleware used or not (Roda's: RodaRulesTest,
# RodaBareRulesTest): sesam's refusal alone, none of the route's writes
# on it, its own header (Retry-After) as Rack has it. Their
# applications answer, their after step then refusing (FrontLate.after):
#
#   POST /late/refused   signed in, then answered; the after step
#                        refusing (api.user!: proof_required)
#   POST /late/limited   alice signed in again, then answered; the after
#                        step confirming her by wrong passwords until
#                        the limit refuses (FrontRules.limited!)
module FrontLate
    include FrontCalls
    include FrontRuleAsserts

    # The after step of `path` by `api`: refusing for /late/...
    def self.after(api, path)
        case path
        when "/late/refused" then api.user!
        when "/late/limited" then FrontRules.limited!(api)
        end
    end

    # FrontErrorRules' after step of a Sinatra application: its own,
    # or FrontLate's.
    def self.sinatra(api, path)
        return after(api, path) if path.start_with?("/late/")
        FrontErrorRules.after(api, path)
    end

    def test_an_after_step_s_refusal_past_a_sign_in_is_sesam_s_alone
        assert_refused_alone call("POST", "/late/refused", {}, peer: LAN),
                             FrontRules::PROOF
        assert_tried
    end

    def test_an_after_step_s_limit_past_a_sign_in_is_sesam_s_alone
        assert_limited call("POST", "/late/limited", {}, **alice)
    end
end

# A sign-in's second step inside a transaction of the application's
# around the request (FrontTransacted#transacted), alice holding an
# authenticator app and a passkey: its refusals are answered inside it,
# and what each wrote before (a failure counted) is kept.
module FrontSecond
    include FrontCalls

    TOTP = Sesam::Totp.new("t" * 32, issuer: "app")

    def test_a_wrong_second_in_a_transaction_leaves_its_sign_in_open
        pending = pending_transacted
        assert_equal [403, "second_refused"],
                     said(second(pending, totp: wrong_code))
        assert_equal 200, second(pending, totp: code).status
    end

    def test_wrong_seconds_in_a_transaction_are_counted
        pending = pending_transacted
        5.times { second(pending, totp: wrong_code) }
        assert_equal [429, "too_many_tries"],
                     said(second(pending, totp: code))
    end

    def test_a_second_with_no_ceremony_leaves_its_sign_in_open
        pending = pending_transacted
        assert_equal [422, "ceremony_closed"],
                     said(second(pending, credential: {}))
        assert_equal 200, second(pending, totp: code).status
    end

    def test_a_pending_sign_in_completes_once_in_a_transaction
        pending = pending_transacted
        got = [code, code(1)].map { second(pending, totp: it) }
        assert_equal [200, [404, "pending_closed"]],
                     [got.first.status, said(got.last)]
    end

    private

    # alice's sign-in by password, the application #transacted, waiting
    # for her second proof: its token.
    def pending_transacted
        secret_held
        key_held
        transacted(settings(second: %w[totp passkey], totp: TOTP))
        got = call("POST", "/session/password",
                   { name: "alice", password: PASSWORD })
        assert_equal 202, got.status, "no second proof was asked"
        JSON.parse(got.body).dig("data", "pending")
    end

    def secret_held
        @secret = TOTP.generate
        Sesam::Totps.new(@store).enrol("alice", TOTP.seal("alice", @secret))
    end

    def key_held
        Sesam::Passkeys.new(@store).add(
            "alice", id: "key", public_key: "none", sign_count: 0, label: "key"
        )
    end

    def second(pending, **proof)
        call("POST", "/session/second", { pending:, **proof })
    end

    def code(ahead = 0) = TOTP.code(@secret, TOTP.step + ahead)

    # A code of no step near now.
    def wrong_code
        ("000000".."000010").find { TOTP.step_of(@secret, it).nil? }
    end
end

# An application wrapping each request in a transaction of its store's
# (the suite's: JsonStore or SequelStore), opened around the whole
# stack, commits once the answer is made: a sign-in made in it still
# sets its session on that answer, on sesam's own route
# (POST /session/password) and on the application's (POST /signing),
# and none is left pending. One rolled back before the answer is made
# gives none, nor any session past it: POST /signing/savepoint, a
# sign-in in a savepoint of the route's own, rolled back (SequelStore
# alone: JsonStore has no savepoint); POST /signing/rolled, with no
# transaction around the request, a sign-in in a transaction of the
# route's own, rolled back (store.rollback!), the route answering 200.
module FrontTransacted
    include FrontCalls
    include FrontSecond

    # Where a request finds the test's store in its env.
    STORE = "test.store"

    # POST /signing/savepoint's route: a sign-in in a savepoint, rolled
    # back, then an answer.
    def self.savepoint(api, env)
        db = env.fetch(STORE).instance_variable_get(:@db)
        db.transaction(savepoint: true) do
            FrontRules.signed!(api)
            raise Sequel::Rollback
        end
        api.answer({})
    end

    # POST /signing/rolled's route: a sign-in in a transaction of the
    # route's, rolled back.
    def self.rolled(api, env)
        store = env.fetch(STORE)
        store.transaction do
            FrontRules.signed!(api)
            store.rollback!
        end
        api.answer({})
    end

    if TestStore::KIND == "sequel"
        def test_a_sign_in_in_a_savepoint_rolled_back_sets_no_session
            transacted
            assert_no_session call("POST", "/signing/savepoint", {},
                                   peer: LAN, STORE => @store)
        end
    end

    def test_a_sign_in_in_a_route_s_transaction_rolled_back_sets_none
        got = call("POST", "/signing/rolled", {},
                   peer: LAN, STORE => @store)
        assert_equal 200, got.status, "the route did not answer"
        assert_no_session got
    end

    def test_a_sign_in_in_a_transaction_around_it_sets_its_session
        transacted
        assert_match(/\A__Host-sesam_session=[^;]/, signed_in)
    end

    def test_a_route_s_sign_in_in_a_transaction_around_it_sets_it
        transacted
        got = call("POST", "/signing", {}, peer: LAN)
        assert_equal [200, SESSION],
                     [got.status, masked(got["set-cookie"].to_s)]
        assert_equal [0], @pending
    end

    private

    # `got` setting no cookie, and the session it would have set (none)
    # admitting no one past it: GET /session unadmitted.
    def assert_no_session(got)
        refute_empty FrontRules.signing, "no sign-in was tried"
        sent = got["set-cookie"].to_s[/\A__Host-sesam_session=[^;]*/]
        cookie = sent ? { "HTTP_COOKIE" => sent } : {}
        after = call("GET", "/session", **cookie)
        assert_equal [nil, 401], [got["set-cookie"], after.status]
    end

    # The application, its Settings `given`, inside a transaction of its
    # store's, the writes
    # its request holds pending once the transaction committed noted
    # (FrontSteps.pending): a write the commit made past the answer is
    # one no answer carries.
    def transacted(given = settings)
        inner = built(given, @reached)
        store = @store
        @pending = pending = []
        @app = lambda do |env|
            answer = store.transaction { inner.call(env) }
            pending << FrontSteps.pending(env)
            answer
        end
    end
end

# What an Api reads past its dispatch (a streamed body's api.body) is
# what its dispatch read, whatever a middleware did to the request's
# rack.input since: POST /swapped/streamed, its body read by the route
# behind FrontSteps::Swapping, then streamed.
module FrontSwapped
    include FrontCalls

    def test_a_stream_reads_the_body_its_dispatch_read
        got = call("POST", "/swapped/streamed", { sent: true }, peer: LAN)
        assert_equal [200, FrontSteps::Swapping::SWAPPED],
                     [got.status, JSON.parse(got.body)]
    end
end

# What a middleware the class uses makes of a refusal on a front that
# dispatches an instance of it behind its middleware (Sinatra, Roda),
# where the refusal reaches it as an answer: GET /published, refused
# behind Publishing.
module FrontPublished
    include FrontCalls

    # Its policy over the refusal's no-store, which it wrote (:published),
    # reaches no client.
    def test_a_refusal_keeps_no_store_under_a_middleware_s_policy
        assert_refused_alone call("GET", "/published", peer: LAN)
        assert_equal [:published], @reached
    end
end

# A middleware the class uses reading the request's body as sesam reads
# it (FrontSteps::Reading, POST /read/body), on a front that dispatches
# an instance of it behind its middleware (Sinatra, Roda): a body
# refused there is sesam's refusal, as the application's own read is.
module FrontReading
    include FrontCalls

    def test_a_middleware_reading_a_refused_body_answers_its_refusal
        got = call("POST", "/read/body", [1], peer: LAN)
        assert_equal [422, "body_not_object"], said(got)
        assert_equal({ **JSON_TYPE, **NO_STORE }, shown(got))
    end
end

# What the application reads of its request on a front that dispatches
# an instance of it behind its middleware (Sinatra, Roda): the request
# it is passed, a middleware's copy of the env among them, as without
# middleware. Their applications answer, behind Copying:
#
#   POST /copied/body      the request's body (api.body)
#   POST /copied/twice     the same
#   POST /copied/after     the same
#   POST /copied/again     refused (api.user!) for the first body
#                          (FrontCopies.again), the same else
#   GET  /kept             answered, its Api kept for Keeping
#   POST /retried/raising  signed in, then Broken raised; answered once
#                          Retrying called it again (FrontSteps.retried)
#   POST /retried/refused  signed in, then refused; the same
module FrontCopies
    include FrontCalls

    # POST /copied/again's answer by `api`, its entry noted.
    def self.again(api, env)
        FrontRules.routed(env)
        api.user! if api.body["call"] == 1
        api.answer(api.body)
    end

    def test_the_body_read_is_the_one_a_middleware_passed_on
        got = call("POST", "/copied/body", { copied: false }, peer: LAN)
        assert_equal [200, { "copied" => true }],
                     [got.status, JSON.parse(got.body)["data"]]
    end

    # A request is dispatched once: a middleware dispatching it again
    # once it answered (twice, each time with a body of its own; as it
    # came, then with another body) is an AnswerError, which leaves
    # the front, no write of the request with it, its route entered
    # once.
    def test_a_second_dispatch_is_an_answer_error
        assert_again call("POST", "/copied/twice", {}, peer: LAN)
        assert_equal %i[copied routed], @reached
    end

    def test_a_dispatch_of_another_input_is_an_answer_error
        assert_again call("POST", "/copied/after", { call: 1 }, peer: LAN)
        assert_equal %i[copied routed], @reached
    end

    # So is one past an exception the front answered, or past a
    # refusal, whose sign-in reaches no answer.
    def test_a_dispatch_again_past_an_exception_is_an_answer_error
        assert_again call("POST", "/retried/raising", {}, peer: LAN)
        assert_equal [:routed], @reached
    end

    def test_a_dispatch_again_past_a_refusal_is_an_answer_error
        assert_again call("POST", "/retried/refused", {}, peer: LAN)
        assert_equal [:routed], @reached
    end

    # And one keeping either answer: the first refused, the second
    # answered.
    def test_a_dispatch_again_past_its_refusal_is_an_answer_error
        assert_again call("POST", "/copied/again", {}, peer: LAN)
        assert_equal %i[copied routed], @reached
    end

    # An Api used once its request was answered (a middleware calling
    # the one the route kept) is an AnswerError, not a refusal.
    def test_an_api_used_past_its_request_is_an_answer_error
        assert_answer_error call("GET", "/kept", peer: LAN),
                            /api\.user! once its request was answered/
    end
end

# The routes the rules add, every front's application answering them
# alike, from its route: [verb, path] => the block, given the request's
# Api, its env, and `again`, a callable dispatching the application
# anew on an env given (nil on bare Rack, which has no dispatch of
# its own: FrontNested), its answer a body or a Rack triplet.
module FrontRoutes
    def self.nested(path)
        ->(api, env, again) { FrontNested.outer(api, env, path, again) }
    end

    # The routes whose route refuses (api.user!), their steps doing the
    # rest.
    REFUSING = %w[/after/refused /copied/secret /published /proxied/refused
                  /proxied/refusing /stood].to_h do |path|
        [["GET", path], ->(api, *) { api.user! }]
    end

    # POST /fronted...'s route: signed in, then a front within
    # refusing (FrontWithin.fronted).
    FRONTED = lambda do |api, env, _|
        FrontRules.signed!(api)
        FrontWithin.fronted(env, api.settings)
    end

    TABLE = {
        **REFUSING,
        %w[POST /limited] => ->(api, *) { FrontRules.limited!(api) },
        %w[POST /limited/rescued] => ->(api, *) { FrontRules.rescued!(api) },
        %w[POST /before/limited] => ->(*) { "never" },
        %w[POST /copied/again] => lambda do |api, env, _|
            FrontCopies.again(api, env)
        end,
        %w[POST /late/refused] => lambda do |api, *|
            FrontRules.signed!(api)
            api.answer({})
        end,
        %w[POST /late/limited] => lambda do |api, *|
            FrontRules.signing << api
            api.sign_in("alice", how: "password")
            api.answer({})
        end,
        %w[POST /signing] => lambda do |api, *|
            FrontRules.signed!(api)
            api.answer({})
        end,
        %w[POST /signing/savepoint] => lambda do |api, env, _|
            FrontTransacted.savepoint(api, env)
        end,
        %w[POST /signing/rolled] => lambda do |api, env, _|
            FrontTransacted.rolled(api, env)
        end,
        %w[GET /counted] => lambda do |api, env, _|
            env[FrontRules::REACHED] << :counted
            api.answer({})
        end,
        %w[POST /fronted/copied] => FRONTED,
        %w[POST /retried/raising] => lambda do |api, env, _|
            FrontSteps.retried(api, env) { raise FrontCalls::Broken }
        end,
        %w[POST /retried/refused] => lambda do |api, env, _|
            FrontSteps.retried(api, env) { api.user! }
        end,
        %w[POST /fronted] => FRONTED,
        %w[POST /fronted/wrapped] => FRONTED,
        %w[HEAD /fronted/head] => FRONTED,
        %w[GET /after/fronted] => FRONTED,
        %w[GET /published/fronted] => FRONTED,
        %w[GET /kept] => lambda do |api, env, _|
            env[FrontSteps::Keeping::API] = api
            api.answer({})
        end,
        %w[POST /nested/session] => nested("/session"),
        %w[POST /nested/inner] => lambda do |api, env, _|
            FrontRules.routed(env)
            api.answer(api.body)
        end,
        %w[POST /nested/inner/refused] => lambda do |api, env, _|
            FrontRules.routed(env)
            api.user!
        end,
        %w[POST /nested/outer] => nested("/nested/inner"),
        %w[POST /nested/refused] => nested("/nested/inner/refused")
    }.freeze

    # `answer` (a body or a Rack triplet) a Rack triplet.
    def self.answer(answer)
        answer.is_a?(Array) ? answer : [200, {}, [answer]]
    end

    # The block of `env`'s route, nil for none.
    def self.act(env) = TABLE[[env["REQUEST_METHOD"], env["PATH_INFO"]]]
end

# A request is dispatched once: a route calling its application again
# (Sinatra's call(env), Roda's class call) on a copy of its env is an
# AnswerError before the inner route runs, no write of the outer
# route's (its sign-in) on any answer, whatever the outer route makes
# of the inner answer. Their applications answer:
#
#   POST /nested/outer     signed in (FrontRules.signed!), then the
#                          application called on /nested/inner with a
#                          body of its own, then answering
#                          (FrontNested.answered) the inner answer
#   POST /nested/refused   the same, the inner call on
#                          /nested/inner/refused, which refuses
#   POST /nested/session   the same, the inner call on /session
#   POST /nested/inner     its body (api.answer), its entry noted
#   POST /nested/inner/refused  refused (api.user!), its entry noted
module FrontNested
    include FrontCalls

    # The outer route's answer by `api`: signed in, its body read, then
    # the inner call of `env` to `path` made by `again`, the
    # application called on a copy of the env, then answered.
    def self.outer(api, env, path, again)
        FrontRules.signed!(api)
        api.body
        given = FrontSteps.input(env, { call: "inner" })
        answered(api, again.call(given.merge("PATH_INFO" => path)))
    end

    # `api`'s answer, given the inner `answer`.
    def self.answered(api, answer)
        status, _, body = answer
        text = +""
        body.each { text << it }
        body.close if body.respond_to?(:close)
        api.answer({ inner: [status, text], body: api.body })
    end

    def test_a_dispatch_from_a_route_is_an_answer_error
        assert_again call("POST", "/nested/outer", { call: "o" }, peer: LAN)
        assert_empty @reached
        assert_tried
    end

    def test_a_dispatch_from_a_route_to_a_refusal_is_an_answer_error
        assert_again call("POST", "/nested/refused", { call: "o" }, peer: LAN)
        assert_empty @reached
    end

    def test_a_dispatch_from_a_route_to_sesam_s_is_an_answer_error
        assert_again call("POST", "/nested/session", { call: "o" }, peer: LAN)
    end
end

# The rules of FrontErrorRules on the close of a body a refusal
# replaced (its GET /proxied/... and /handled/closing).
module FrontErrorCloses
    include FrontCalls

    def test_a_discarded_body_s_close_writes_nothing_on_a_refusal
        assert_refused_alone call("GET", "/proxied/refused", peer: LAN)
        assert_equal [:proxied], @reached
    end

    # A refusal a discarded body's close raises is no refusal sesam
    # answers: it decided nothing before the answer was made, and is an
    # AnswerError, which leaves the front, none of the writes with it.
    def test_a_discarded_body_s_close_refusing_is_an_answer_error
        got = call("GET", "/proxied/refusing", peer: LAN)
        assert_equal [500, "Sesam::Web::AnswerError", nil, [:proxied]],
                     [got.status, got.headers["x-rescued"], cookie(got),
                      @reached]
    end

    # The close of the body an after step's refusal replaced refusing
    # is an AnswerError, which leaves the front, Sinatra's handling of
    # an after filter's exception past an error block swallowing none.
    def test_a_refusing_close_past_an_error_block_is_an_answer_error
        got = call("GET", "/handled/closing", peer: LAN)
        assert_equal [500, "Sesam::Web::AnswerError", nil, [:refusing]],
                     [got.status, got.headers["x-rescued"], cookie(got),
                      @reached]
    end

    # A body the refusal replaced is closed, as Rack asks of whoever
    # drops one, even one no after step swapped.
    def test_a_body_a_refusal_replaced_is_closed
        assert_refused_alone call("GET", "/proxied/closed", peer: LAN)
        assert_equal [:closed], @reached
    end
end

# The rules of FrontRules where an error block answers (Sinatra's
# error and not_found blocks, Roda's error_handler and status
# handlers), held by the fronts that have them, whose applications
# answer as well:
#
#   GET /handled/refused   an error block's answer, an after step on
#                          it signing in, then refusing
#   GET /handled/raising   the same, the after step raising instead
#   GET /handled/signed    an error block signing in, then answering
#   GET /handled/refusing  an error block signing in, then refusing
#   GET /handled/halted    an error block signing in, then halting 503
#                          with api.answer
#   GET /handled/plain     an error block signing in, then answering a
#                          text of its own, an after step on it raising
#   GET /before/missing    signed in by a before step, no route then
#   GET /rescued/missing   a 404 whose block signs in, then raises
#   GET /rescued/halted    signed in, a 500 whose block signs in, then
#                          raises
#   GET /rescued/raised    an error block raising, an after step
#                          signing in past it
#   GET /proxied/refused   refused, then an after step swapping in a
#                          body whose close signs in
#   GET /proxied/refusing  the same, the close refusing
#   GET /proxied/closed    a body whose close is noted in `reached`,
#                          then an after step refusing
#   GET /handled/dropped   signed in, then an IOError, its error block
#                          answering
#   GET /stood             refused, then an after step raising IOError
#   GET /handled/closing   an error block's answer, its body's close
#                          refusing (FrontErrorRules.refusing), then an
#                          after step refusing
#
# Every route of them raises an IOError first, but /proxied/refused,
# /proxied/refusing, /proxied/closed and /stood, which refuse, and
# /rescued/missing and /rescued/halted.
module FrontErrorRules
    include FrontRules
    include FrontErrorCloses
    include FrontTransacted

    # The body an after step of /proxied/... swaps in: its close noted
    # (:proxied, FrontRules#call), then refusing, for
    # /proxied/refusing, or signing in.
    def self.proxy(api, env)
        Rack::BodyProxy.new([]) do
            env[FrontRules::REACHED] << :proxied
            next api.user! if env["PATH_INFO"] == "/proxied/refusing"
            FrontRules.signed!(api)
        end
    end

    # A body whose close is noted (:refusing, FrontRules#call), then
    # refuses.
    def self.refusing(api, env)
        Rack::BodyProxy.new([]) do
            env[FrontRules::REACHED] << :refusing
            api.user!
        end
    end

    # The route of /handled/... by `api`: an IOError, past a sign-in
    # for /handled/dropped.
    def self.raising(api, path)
        FrontRules.signed!(api) if path == "/handled/dropped"
        raise IOError
    end

    # The block of a 404 or a 500 of `path`, answering by `api`:
    # raising past a sign-in on /rescued/..., the not-found answer
    # else.
    def self.status(api, path)
        return api.answer({ found: false }) unless path.start_with?("/rescued/")
        FrontRules.signed!(api)
        raise FrontCalls::Broken
    end

    # The after step of /handled/... on its error block's answer, and
    # of /stood on its refusal.
    def self.after(api, path)
        case path
        when "/stood" then raise IOError
        when "/handled/refused" then FrontRules.refusing!(api)
        when "/handled/closing" then api.user!
        when "/handled/plain" then raise ArgumentError
        when "/handled/raising"
            FrontRules.signed!(api)
            raise ArgumentError
        end
    end

    def test_an_after_step_s_refusal_on_an_error_block_s_answer_is_sesam_s
        assert_refused_alone call("GET", "/handled/refused", peer: LAN), PROOF
        assert_tried
    end

    # The error block's own write (its media type, its body: no status
    # block's) is its answer's.
    def test_an_after_step_raising_on_an_error_block_s_answer_drops_its_writes
        got = call("GET", "/handled/raising", peer: LAN)
        assert_equal [500, "application/json", {}, nil],
                     [got.status, got.headers["content-type"],
                      JSON.parse(got.body)["data"], cookie(got)]
        assert_tried
    end

    # An error block that ends normally is a normal end.
    def test_an_error_block_s_sign_in_reaches_its_answer
        got = call("GET", "/handled/signed", peer: LAN)
        assert_equal [500, SESSION], [got.status, cookie(got)]
    end

    # An error block's sign-in, its last write, survives an after step
    # raising on its answer, which takes back its own writes alone: under
    # a transaction around the request too, where the sign-in's cookie
    # waits for the commit.
    def test_an_error_block_s_last_sign_in_survives_a_raising_after_step
        assert_equal [500, "handled", SESSION], handled_plain
    end

    def test_an_error_block_s_last_sign_in_survives_it_in_a_transaction
        transacted
        assert_equal [500, "handled", SESSION], handled_plain
    end

    def test_an_error_block_s_refusal_carries_no_sign_in_it_made
        assert_refused_alone call("GET", "/handled/refusing", peer: LAN), PROOF
        assert_tried
    end

    def test_an_error_block_s_halt_keeps_its_writes
        got = call("GET", "/handled/halted", peer: LAN)
        assert_equal [503, "application/json", SESSION],
                     [got.status, got.headers["content-type"], cookie(got)]
    end

    # A request no route answers ends normally, its not-found answer
    # with what a before step wrote.
    def test_a_before_step_s_sign_in_reaches_the_answer_no_route_made
        got = call("GET", "/before/missing", peer: LAN)
        assert_equal [404, { "found" => false }, SESSION],
                     [got.status, JSON.parse(got.body)["data"], cookie(got)]
    end

    def test_a_raising_not_found_block_s_sign_in_reaches_no_rescue
        assert_rescued call("GET", "/rescued/missing", peer: LAN)
    end

    def test_a_raising_status_block_s_writes_reach_no_rescue
        assert_rescued call("GET", "/rescued/halted", peer: LAN)
    end

    def test_an_after_step_s_sign_in_reaches_no_rescue_of_an_error_block
        assert_rescued call("GET", "/rescued/raised", peer: LAN)
    end

    # What a route wrote before an exception its error block answers
    # is not that block's answer's.
    def test_an_error_block_s_answer_carries_none_of_the_route_s_writes
        got = call("GET", "/handled/dropped", peer: LAN)
        assert_equal [500, {}, nil],
                     [got.status, JSON.parse(got.body)["data"], cookie(got)]
        assert_tried
    end

    # An after step raising once a refusal was made leaves it standing.
    def test_an_after_step_raising_past_a_refusal_leaves_it_standing
        assert_refused_alone call("GET", "/stood", peer: LAN)
    end

    private

    # The status, body and cookie of GET /handled/plain.
    def handled_plain
        got = call("GET", "/handled/plain", peer: LAN)
        [got.status, got.body, cookie(got)]
    end

    # `got` Rescuing's 500, no cookie on it, and none pending where it
    # rescued: a sign-in tried before, taken back.
    def assert_rescued(got)
        assert_equal [500, "rescued", nil], [got.status, got.body, cookie(got)]
        assert_equal [0], @pending
        assert_tried
    end
end
