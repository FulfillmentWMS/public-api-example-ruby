# INSPIRE public API example (Ruby)

A small console program that signs in with an **INSPIRE API key** and calls the **INSPIRE public REST API**:
warehouses, client accounts, shipping orders, one order in full, inventory and open warehouse tasks.

It is meant to be read: [`inspire_client.rb`](lib/inspire_client.rb) is the whole sign-in and calling pattern, and [`bin/inspire_example`](bin/inspire_example) shows one call per command. Copy what you need.

The same example is also available in [Java](https://github.com/FulfillmentWMS/public-api-example-java), [C#](https://github.com/FulfillmentWMS/public-api-example-csharp), [Python](https://github.com/FulfillmentWMS/public-api-example-python), [Node.js](https://github.com/FulfillmentWMS/public-api-example-node).

## What you need

- **Ruby 3.0 or newer**. No gems to install: only the standard library (`net/http`, `json`).
- **An INSPIRE API key** (required: the program can't sign in without one). An INSPIRE administrator makes one in
  **Admin › Security › Users › (a user) › API keys** and copies it when it is shown (it is shown only once). Your
  INSPIRE license must include public API keys; if the API keys section isn't there, ask your INSPIRE account team.

Good practice: give each program **a user of its own** with only the roles, accounts and warehouses it needs. The
program acts as that user, so it sees and may do exactly what the user may. Signing in to INSPIRE in a browser as
the same user ends the program's session, and the other way round.

## Get it running

**1. Install Ruby.** Install [Ruby 3.0+](https://www.ruby-lang.org/en/documentation/installation/) (macOS: `brew install ruby`; Windows: [RubyInstaller](https://rubyinstaller.org/)), then check it:

```bash
ruby --version
```

**2. Download this example**, with git or as a ZIP from the green **Code** button on GitHub:

```bash
git clone https://github.com/FulfillmentWMS/public-api-example-ruby.git
cd public-api-example-ruby
```

Nothing else to install: no gems needed.

**3. Get an INSPIRE API key** from your INSPIRE administrator (see above), and set it in your terminal for the program
to read. The program never asks for it in any other way.

## Run it

```bash
export INSPIRE_API_KEY='INSPIRE-...'        # Windows PowerShell: $env:INSPIRE_API_KEY = 'INSPIRE-...'

ruby bin/inspire_example                     # a short tour
ruby bin/inspire_example warehouses
ruby bin/inspire_example accounts
ruby bin/inspire_example orders WAITING_PICK
ruby bin/inspire_example order <order_id>
ruby bin/inspire_example inventory SKU-123
ruby bin/inspire_example tasks
```

Keep the key out of your code and out of any repository, like a password. If it is ever seen by someone it
shouldn't be, turn it off in INSPIRE and make a new one.

## How it works

1. **The key** is one value, `INSPIRE-` followed by base64url of four lines: the API's address, the token address, a
   client id and a secret. The program never needs to be told your server's address.
2. **An access token.** `POST <token address>` with `grant_type=client_credentials`, `client_id` and `client_secret`
   (form encoded) answers `{"access_token": "...", "expires_in": 900}`. The token is good for 15 minutes; the client
   asks for a new one a minute before it runs out.
3. **Calls.** Every call sends `Authorization: Bearer <access token>` to a path under the API's address, for example
   `GET /v1/api/pub/lists/facilities/query` or `POST /v1/api/pub/order/orders/query` with a JSON body.

The key reaches only the public API (`/v1/api/pub/...`). Lists and queries return only the user's own accounts and
warehouses, newest first, `limit` rows at a time (default 100, at most 1,000) with `offset` to page.

## When INSPIRE says no

Every refusal is JSON `{"code": "...", "message": "..."}`; the message is written for people.

| Status | Code | What to do |
|---|---|---|
| 400 | `BadInput` | Fix the request; the message says which field. A filter a query doesn't use is refused, not ignored. |
| 401 | `Unauthorized` / `invalid_client` | The token ended or the key is wrong or turned off: get a new token, or a new key. |
| 403 | `NoPermission` | The key's user lacks a permission; the message names what to ask your administrator for. |
| 403 | `FeatureNotLicensed`, `PublicApiOff` | Your license doesn't include it; ask your INSPIRE account team. |
| 404 | `NotFound` | None of the user's records has that id. |
| 409 | (a refusal's own code) | Understood but refused; the message says why. |
| 429 | `RateLimited` | Over your license's calls a minute. Wait the `Retry-After` seconds, then try again. |
| 500 | `ServerError` | INSPIRE's side; worth trying again later. |

**Rate limits.** Your license allows a number of public API calls a minute (for the whole license, and for each key).
Every answer carries `RateLimit-Limit`, `RateLimit-Remaining` and `RateLimit-Reset`. The client waits and retries on
429 for you; a program that makes many calls should also pace itself by `RateLimit-Remaining`.

## The API reference

Your INSPIRE server publishes the full public API as an OpenAPI document at
`https://<your API host>/rest/swagger/openapi.json`. Load it into any OpenAPI viewer, or generate a typed client
from it.

## License

Apache License 2.0; see [LICENSE](LICENSE). Copyright 2025–2026 Fulfillment WMS.
