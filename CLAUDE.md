# CLAUDE.md

## Data rule

A read-only server: no tool can create, modify or delete anything. Only GET requests are made to the Indexa Capital API. Do not add a non-GET method, a caller-supplied path, or a passthrough tool.

Tests run against fakes: `FakeTokenSource`, `FakeTransport` and `RoutedTransport` (an invented token and an in-memory API), `FakePresence`, stand-in programs such as `/bin/echo` in place of `security`, and `URLProtocol` classes that answer `*.example.test` in memory. Never the owner's real accounts or real token.

Debugging against live data is the owner's call. Ask in chat as an explicit choice they can pick, saying exactly what you will run, which live data it would touch, and what it would create, change or delete. A yes covers that run only. Anything that runs `KeychainTokenSource()` (its default initialiser runs the real `security` lookup) or `URLSessionTransport()` against `api.indexacapital.com` touches the owner's real token and real portfolio. The only Keychain call a test may make is `KeychainPresence` with an invented service name.

## What this is

A Swift 6 stdio server exposing five read-only tools over the Indexa Capital REST API, with no third-party dependency: networking is URLSession, the token comes from the `security` tool macOS ships. `VersionTests` fails if a package appears.

## API

Four fixed paths on `https://api.indexacapital.com`, always `GET`, with the token in `X-AUTH-TOKEN`: `/users/me`, `/accounts/{code}`, `/accounts/{code}/portfolio`, `/accounts/{code}/performance`. `ToolCatalog.Endpoint` is the only place a path is built. Account codes must be `AccountCode.lengths` ASCII characters from `A-Z0-9` after trimming and uppercasing before they go into a path. Redirects are refused, a request times out after `URLSessionTransport.defaultTimeout`, and a body is capped at `IndexaCapitalAPI.maximumBodyBytes`, or `PerformanceResponse.maximumBodyBytes` for the performance response, which grows by a day every day the account is open.

Reference: [Indexa Capital API v1](https://indexacapital.com/en/api-rest-v1). It documents no pagination, JSON as the only response format, and no query parameter on any of the four endpoints, so less data can only be returned by leaving it out here. The live API returns members the reference does not list.

`/accounts/{code}/performance` holds a row for every day since the account was opened, so it is the one response that is not passed through. `PerformanceResponse` returns the summary, adds daily data only for the days `from_date` and `to_date` select (at most `maximumDays` per call, refused beyond that) and the projection only when `projection` is true, and says what was left out in a text block of its own. Those arguments are read by `PerformanceSelection` through `Arguments`, checked before any request, and never put into a request. Daily data is found by shape, not by name. Decoding and re-encoding sorts the keys and shortens the numbers; it must never compute or summarise.

## The token and the status tool

- The token is read on every call by running `security find-generic-password -s indexa-capital-api -a "$USER" -w`, within `KeychainTokenSource.defaultTimeout` for a locked Keychain; empty or overlong output (`longestOutput`) counts as no token. The item is created by `security add-generic-password`, which puts `/usr/bin/security` on its access list, so reading it through `security` never prompts. Reading it from this process would prompt once and after every change of signature, so `SecItemCopyMatching` is used only by `KeychainPresence`, and `RepositoryContentTests` fails if it appears elsewhere.
- `indexa_capital_status` makes no request and never reads the token: `KeychainPresence` asks the Keychain for the item's attributes only, with an `LAContext` that forbids interaction, so no dialog can appear. A test double, `FakePresence`, stands in for it everywhere else.

## Names and objects

- Every tool returns a `ToolReply`: the content and the objects it touched, so a tool cannot leave them out. A result that concerns accounts starts with a text block that names each beside its code (`AccountNaming`): the account's `name`, otherwise its `type` and `status`, never an amount. `AccountNames` remembers them for the process.
- For a portfolio or a performance result the name comes from the account's own details, read once with the fixed account path and remembered. A failed read of the name is not a failure of the call: the line then says only `account`.
- The line counts toward the longest result: `PerformanceResponse.select` takes the characters it reserves, and a passthrough body is refused when the line and the body together are too long.

## Surface not used

- Any non-GET method, any caller-supplied path, any passthrough tool. The path table is closed by design; do not open it.
- The rest of the Keychain Services API.
