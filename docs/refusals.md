# What sesam says

Back to the [README](../README.md).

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

