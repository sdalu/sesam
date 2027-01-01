# The settings

Back to the [README](../README.md).

The settings for the usual ways to sign in, to copy and adapt, are in
[Common configurations](configurations.md).

## At a glance

Every keyword `Sesam::Settings.new` takes, the default it has where
it is left out, and the guide whose prose describes it:

| Setting | Default | Described in |
| --- | --- | --- |
| `store` | required | [Users](users.md#stores) |
| `lan` | `[]` | [Proxies](proxies.md#who-is-calling) |
| `proxies` | `[]` | [Proxies](proxies.md#the-caller-behind-proxies) |
| `api_keys` | `false` | [Proxies](proxies.md#what-a-caller-may-present) |
| `own_keys` | `false` | [Proxies](proxies.md#what-a-caller-may-present) |
| `own_sessions` | `false` | [Sessions](sessions.md#sessions-kept-in-the-store) |
| `sign_in` | `[]` | [Proxies](proxies.md#what-a-caller-may-present) |
| `sign_in_named` | `false` | [Hooks](hooks.md#signing-in-by-an-address) |
| `passwords` | `:kept` | [Hooks](hooks.md#passwords-kept-elsewhere) |
| `second` | `[]` | [Proxies](proxies.md#what-a-caller-may-present) |
| `confirm_only` | `[]` | [Proxies](proxies.md#what-a-caller-may-present) |
| `cookie_path` | `"/"` | [Sessions](sessions.md#sessions) |
| `session` | `nil` | [Sessions](sessions.md#sessions) |
| `passkey` | `nil` | [Passkeys](passkeys.md#passkeys) |
| `throttle` | `nil` | [Counting failures](limits.md#counting-failures) |
| `recovery_daily` | `nil` | [Counting failures](limits.md#counting-failures) |
| `outbox_timeout` | `30` | [Hooks](hooks.md#the-hooks-one-by-one) |
| `limits` | `{}` | [Routes](routes.md#bodies-and-limits) |
| `reserved` | `[]` | [Users](users.md#names) |
| `app` | `"sesam"` | [Proxies](proxies.md#refused-settings) |
| `invitation` | `nil` | [Proxies](proxies.md#what-a-spent-invitation-does) |
| `recovery` | `nil` | [Proxies](proxies.md#what-a-spent-invitation-does) |
| `fresh_for` | `nil` | [Proxies](proxies.md#freshness) |
| `totp` | `nil` | [Proxies](proxies.md#what-a-caller-may-present) |

## Making one

`Sesam::Settings.new(store:, **given)` is what an application tells
sesam, in one place, frozen once made. `store:` is the one keyword
with no default; a keyword of none of those above is refused
(`Sesam::Error`, "not a setting"), as is a value no gate could work
with: what each check refuses is listed in
[Refused settings](proxies.md#refused-settings). A `nil` default is
no value given, which each setting reads in its own way: `throttle`
and `recovery_daily` made when `nil` (a quarter of an hour's window,
a day's; an application of several processes gives both, [Several
processes](limits.md#several-processes)), `fresh_for` with no default at
all where a session is given, refused without one
([Freshness](proxies.md#freshness)).
`proxies` is empty by default for an application of API keys alone:
with a `session` or a `lan` it is said, `[]` for none
([Listing the proxies](proxies.md#listing-the-proxies)).
