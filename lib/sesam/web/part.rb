# frozen_string_literal: true

module Sesam
    module Web
        # A route of a Part's (its ROUTES): the verb and path, the
        # method of the Part that answers it, whether it is open to
        # all (reached unadmitted: Request#run), and the setting it is
        # there under (`under`: a question of the Settings', nil for a
        # route always there), without which its path is the
        # application's.
        Route = Data.define(:verb, :path, :action, :open, :under) do
            def initialize(verb:, path:, action:, open: false, under: nil)
                super
            end

            # Whether the route is sesam's under `settings`.
            def there?(settings) = under.nil? || settings.public_send(under)

            # A route reached unadmitted.
            def self.open_to_all(verb, path, action)
                new(verb, path, action, true)
            end
        end

        # What a route set and the request's collaborators (Limits,
        # Ceremony, Confirm) are made of: a plain object taking the
        # request's Request, never a helper of the application's, so
        # that no name of sesam's is added to it. It reaches the
        # application through that Request alone: the answer, its
        # status, headers and cookies (the Request's Output), the
        # params, and the hooks (#hook, the Endpoint's Hooks).
        class Part
            def initialize(request)
                @request = request
            end

            private

            def sesam_request = @request

            # `asked` (the kinds a hook or a `by:` gave, as text) where
            # each is among `named`: a kind outside what the settings
            # name (`what`) is the application's error (Sesam::Error
            # naming `by`, the hook), never passed over.
            def named!(asked, named, by, what)
                kinds = asked.map(&:to_s)
                stray = kinds - named
                return kinds if stray.empty?
                raise Sesam::Error, "#{by}: #{stray.join(", ")}, not in " \
                                    "#{what}"
            end

            # Hook `name` of the Endpoint's (Request#hook), but notify,
            # delivered after the answer (#notify).
            def hook(name, *) = @request.hook(name, *)

            def notify(name, kind) = @request.notify(name, kind)

            def sesam = @request.settings

            def part(kind) = @request.part(kind)

            def limits = @request.part(Limits)

            def ceremony = @request.part(Ceremony)

            def confirm = @request.part(Confirm)

            def answer(data) = @request.answer(data)

            def status(code) = @request.status(code)

            def headers(...) = @request.headers(...)

            def cookie(name, value) = @request.cookie(name, value)

            # A header or a cookie the refusal owns (Output#kept_headers).
            def kept_headers(given) = @request.output.kept_headers(given)

            def kept_cookie(name, value)
                @request.output.kept_cookie(name, value)
            end

            def params = @request.params

            # The block given the request's store (Request#store): the
            # one open already where the request holds one.
            def store(&) = @request.store(&)

            # Users, given to the block, in the request's store.
            def with_users(&) = @request.with_users(&)

            # The block, given the store and the Change, as `name`'s
            # change of `kind` (Change#commit).
            def change(name, kind)
                change = Change.new(@request, name, kind)
                change.commit { yield it, change }
            end

            # The generations a Change of the request holds (Request#held).
            def held = @request.held

            # The token service (Tokens), nil where no session is given.
            def tokens = sesam.tokens

            # A token of `purpose` for `name`, carrying `data`, bound to
            # `gens`, else to theirs as read here (Tokens#issue);
            # Users::Error user_unknown for a user removed meanwhile, which
            # the request answers as gone (Request#gone!).
            def token_for(purpose, name, data:, gens: nil)
                store do |store|
                    gens ||= sesam.users_in(store).gens(name) or
                        raise Users::Error.new(:user_unknown, name:)
                    tokens.issue(purpose, name, store:, data:, gens:)
                end
            end

            # The proof kind this Part is the prover of (Proof#prover).
            def own_proof
                Proofs.proved_by(self.class.name.split("::").last.to_sym)
            end

            # 404 as the kind this Part proves says (Proof#off) where it
            # is no proof here (Settings#confirms).
            def offered!
                proof = own_proof
                return if sesam.confirms.include?(proof.kind)
                sesam_request.refuse(404, proof.off)
            end
        end
    end
end
