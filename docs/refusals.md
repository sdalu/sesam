# What sesam says

Back to the [README](../README.md).

## At a glance

Each code of `Sesam::MESSAGES`, the HTTP status a route answers it at
(`none` for a code only the core's `Users` raises, as a
`Users::Error`), and its English, `%{name}` marking a value. An
application refusing with a code of its own route picks the status:
the change-of-address example refuses `change_refused` at 422, where
sesam itself answers it at 409.

| Code | Status | English |
| --- | --- | --- |
| `sign_in_required` | 401 | `sign in, or send a key from this network: Authorization: Bearer KEY` |
| `user_required` | 403 | `this needs a user signed in: open your invitation link` |
| `proof_required` | 403 | `this needs you to have signed in yourself, just now: sign in again` |
| `session_required` | 403 | `this change needs a signed-in session, not a key` |
| `confirmation_required` | 403 | `this needs your %{by} to confirm it is you` |
| `confirmation_unavailable` | 403 | `this cannot be confirmed by what you can give here: ask for an invitation` |
| `cross_origin` | 403 | `a write from another origin is refused` |
| `change_refused` | 409 | `the application refused this change` |
| `change_conflict` | 409 | `this changed meanwhile: look again and retry` |
| `second_refused` | 403 | `this second proof is refused` |
| `second_unavailable` | 403 | `this sign-in needs a second proof none of yours can give: ask for an invitation` |
| `recovery_unavailable` | 403 | `this link needs your %{by}, which is not offered here: ask for an invitation` |
| `recovery_passkey_held` | 403 | `a recovery link cannot add a passkey while you hold one: spend it with a password` |
| `pending_closed` | 404 | `this sign-in is not open any more: sign in again` |
| `too_many_tries` | 429 | `too many tries: wait, at most %{seconds} seconds, and try again` |
| `forwarded_conflict` | 400 | `the proxy's Forwarded and X-Forwarded-For do not name the same client` |
| `sign_in_off` | 404 | `signing in is not configured here` |
| `password_off` | 404 | `passwords are not offered here` |
| `passkey_off` | 404 | `passkeys are not configured here` |
| `security_key_off` | 404 | `security keys are not offered here: no second proof asks one` |
| `totp_off` | 404 | `authenticator apps are not offered here` |
| `code_off` | 404 | `codes by mail are not offered here` |
| `recovery_off` | 404 | `links are not asked for here` |
| `sign_in_refused` | 403 | `name or password refused` |
| `current_password_refused` | 403 | `the current password is refused` |
| `passkey_refused` | 403 | `passkey refused` |
| `passkey_unknown` | 404 | `no such passkey` |
| `passkey_none` | 403 | `no passkey of yours can confirm this` |
| `passkey_not_registered` | 422 | `this passkey could not be registered` |
| `passkey_registered` | 422 | `this passkey is registered already` |
| `totp_enrolled` | 409 | `an authenticator app is set up already` |
| `totp_none` | 404 | `no authenticator app is set up` |
| `code_not_sent` | 422 | `the code could not be sent: try again later` |
| `ceremony_closed` | 422 | `this ceremony is not open: used, lapsed or missing; start again` |
| `invitation_closed` | 404 | `this invitation is not open: used, lapsed or replaced by a newer one` |
| `token_closed` | 404 | `this link is not open: used, lapsed or withdrawn` |
| `body_not_said_json` | 415 | `body: Content-Type application/json` |
| `body_not_json` | 422 | `body: not JSON` |
| `body_not_object` | 422 | `body: a JSON object` |
| `body_too_large` | 413 | `body: at most %{most} bytes` |
| `body_not_text` | 422 | `body: text only (UTF-8, no NUL)` |
| `password_missing` | 422 | `password: needed` |
| `credential_missing` | 422 | `credential: the authenticator's answer, an object` |
| `password_too_short` | 422 | `a password is %{shortest} characters at least` |
| `password_control_characters` | 422 | `a password has no control characters` |
| `password_malformed` | 422 | `a password is valid text (UTF-8)` |
| `user_name_malformed` | none | `bad user name "%{name}": ASCII letters, digits, _ . - (32 at most)` |
| `user_name_reserved` | none | `%{name} is reserved` |
| `user_exists` | none | `user %{name} exists already` |
| `user_unknown` | none | `no user %{name}` |
| `key_unknown` | none | `%{name} has no key %{id}` |
| `key_id_malformed` | none | `a key's id is a number: %{id}` |
| `address_unknown` | none | `%{name} is not known at %{address}` |
| `address_loopback` | none | `%{address} is every caller through a socket or a proxy here: not one person's` |
| `address_network` | none | `one address, not a network: %{address}` |
| `address_malformed` | none | `not an IP address: "%{address}"` |

## In full

Run options: --seed 16330

# Running:

FF.F

Finished in 0.025912s, 154.3676 runs/s, 347.3271 assertions/s.

  1) Failure:
RefusalsTableTest#test_each_status_is_where_the_code_is_refused [test/refusals_table_test.rb:18]:
no 'At a glance' part in docs/refusals.md.
Expected nil to not be nil.

  2) Failure:
RefusalsTableTest#test_each_english_is_the_codes [test/refusals_table_test.rb:18]:
no 'At a glance' part in docs/refusals.md.
Expected nil to not be nil.

  3) Failure:
RefusalsTableTest#test_every_code_has_a_row_and_no_other_has [test/refusals_table_test.rb:18]:
no 'At a glance' part in docs/refusals.md.
Expected nil to not be nil.

4 runs, 9 assertions, 3 failures, 0 errors, 0 skips
Every refusal a person may read is a code of `Sesam::MESSAGES`, with
its English there and its values named (`%{shortest}`): a
`Sesam::Message`, `code` and `values`, its `to_s` the English. The
routes answer the code and values beside the English, and hand the
application's `refusal` the Message itself, so a page in another
language translates by code and places the values where its own words
want them; it never matches on the English, which may be reworded. A
`Users::Error` carries one too (`said`), for what an administrator
names (a user, a key, an address) and the rules of a new password.

```ruby
said = Sesam::Message.new(code: :password_too_short,
                          values: { shortest: 12 })
said.to_s                                 # "a password is 12 ..."
Sesam::Message.values_of(:key_unknown)    # [:name, :id]
```

A Message is made only for a code in `MESSAGES` with exactly the values
its English names, and the table is frozen: an application's test can
assert that its own table has every key of `MESSAGES`, each with the
values `values_of` gives. The codes and their value names are part of
sesam's interface; one added, renamed or dropped is a change to it.

What is not translated, being vocabulary a page turns into words of its
own: the JSON keys and the `field` named, `via` (`credential`, `lan`),
`how` (`password`, `passkey`, a pair such as `password+totp`, `link`,
`as`, `key`, `lan`, `app`),
the caller's name (`lan:ADDR`, `APP:NAME`), the ways in of
`X-App-Sign-In` (`password passkey recover`), the headers and the
cookies' names. Moments are ISO 8601 with their offset, numbers are
numbers: formatting either is the page's. The passkeys' `name` (by
default `Sesam`) is what the browser's own dialog shows, and the
application gives it in its language. What is said on the server's
output (a link that could not be handed over) is for whoever runs it,
in English.

