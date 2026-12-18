# indexa-capital-mcp

A local MCP server, written in Swift with no external dependencies, that gives Claude read-only access to your Indexa Capital investment accounts through `api.indexacapital.com`. It ships as a Claude extension, and each of its five tools is a permission switch in Claude. The token lives in the macOS Keychain and never leaves your machine except in the requests to the API.

Not affiliated with, endorsed by, or connected to Indexa Capital.

## Tools

| Tool | Effect | What it does |
|---|---|---|
| `indexa_capital_get_account` | read | Reads the basic information of one account, its status and its risk profile, from the Indexa Capital API (GET /accounts/{account}). |
| `indexa_capital_get_performance` | read | Reads the performance of one account, its returns, volatility and monthly history, from the Indexa Capital API (GET /accounts/{account}/performance). To name the account it may also read the account's own details once (GET /accounts/{account}). Daily data (valuation, cash flows and return index per day) is read only for the days that from_date and to_date select, at most 31 per call, and the projection only when projection is true. |
| `indexa_capital_get_portfolio` | read | Reads the current portfolio of one account, its positions and its valuation, from the Indexa Capital API (GET /accounts/{account}/portfolio). To name the account it may also read the account's own details once (GET /accounts/{account}). |
| `indexa_capital_status` | read | Checks whether an API token is stored in this Mac's login Keychain, in the item the other tools read (service indexa-capital-api, account your macOS user name). It makes no request to Indexa Capital and never reads the token: only whether the item exists, and it shows no Keychain dialog. |
| `indexa_capital_get_user` | read | Reads the authenticated user's data and the list of their accounts, with their codes, from the Indexa Capital API (GET /users/me). |

Every result that concerns an account starts with a line that names it beside its code: its name when the API gives one, otherwise its type and status. The API's own JSON follows, unmodified, except for the performance result, which leaves out the daily data and the projection unless the call asks for them and says what it left out.

## What it can reach

The server runs inside the macOS App Sandbox, with the entitlements in `Resources/entitlements.plist`.

- It connects to `api.indexacapital.com` over https and nowhere else, with fixed paths and the GET method only, and it refuses redirects. The sandbox cannot narrow a network entitlement to one host; the code does.
- It reads the token through `/usr/bin/security`, from the login Keychain item `indexa-capital-api`, on every call. That tool is on the item's access list, so no dialog appears.
- `indexa_capital_status` asks the Keychain whether the item exists, without reading the token and without showing a dialog, and makes no request.
- It opens no file other than its log, sends no Apple event and opens no app. macOS asks for no permission.

## Log

Every call is logged to `~/Library/Logs/codes.eneko.mcp/indexa-capital-mcp-<date>.jsonl`, one JSON object a line, readable by your account only and kept for 90 days. A line holds the time, the server and its version, the tool, its effect, the kind of object, the name and code of each account it touched, how many there were, the outcome, the kind of error and the duration. An account's name is its own name or its type and status. It never holds an amount, a position, a response, the value of an argument or the token.

## Install

### Requirements

- macOS 26 or later, Apple silicon
- Swift 6.0 or later, only to build from source (it comes with Xcode or the Command Line Tools)
- An Indexa Capital account and API token

### Build and install

Releases on GitHub carry the source only, with no package, so you build the package yourself. With Xcode or its command line tools installed, run `./scripts/pack.sh` from the repository folder. It builds the release binary for Apple silicon, signs it, checks the sandbox and the tools, and writes `dist/indexa-capital-mcp.mcpb`. The extension's icon is taken from the Indexa Capital app on this Mac at packing time, and the package falls back to a neutral drawing, `Resources/icon.png`, where that app is missing. Then open `dist/indexa-capital-mcp.mcpb` with Claude Desktop: double-click it, or choose Settings › Extensions › Advanced settings › Install Extension. Installing does not restart a running server: quit Claude Desktop completely and reopen it.

### Signing

A binary needs a signature to run on Apple silicon at all. The Swift build leaves one made by the linker, which macOS treats as signed by nobody, so the packaging script always signs the binary again.

Unless told otherwise, it signs ad hoc: a signature with no certificate behind it. That is enough to run the server. This server asks macOS for no permission, so there is no dialog either way, and the token is read by `/usr/bin/security`, not by this binary, so the signature does not affect the Keychain.

A certificate of your own only gives the binary an identity that stays the same across rebuilds: set `MCPB_SIGN_IDENTITY` to its hash before running the script.

### Set up

Create (or regenerate) your token at indexacapital.com, in settings, API. A token that has passed through a clipboard, a chat or your shell history should be regenerated.

The command below asks for the token in a secure prompt. Do not paste it into the command, so it never lands in your shell history. `-U` updates the item if it already exists, so re-running it after regenerating your token replaces it instead of leaving two items the lookup would pick between:

```bash
security add-generic-password -s indexa-capital-api -a "$USER" -U -w
```

Ask Claude to call `indexa_capital_status`: it says whether the item exists, without reading it. Then ask it to call `indexa_capital_get_user`, which returns your data and the code of each of your accounts.

### Development

```bash
swift build --build-tests
swift test
```

The suite needs no token and touches no account: it runs against an invented token, an in-memory API, stand-in programs in place of `security`, and `URLProtocol` classes that answer `*.example.test` hosts in memory. A check against the real API with your real portfolio is a deliberate, separate step; see `CLAUDE.md`.

## Known limits

- The token is not read-only. Indexa Capital's API accepts `POST` for contributions and withdrawals with the same token. This server is the cage that turns it into read-only: security depends on the token existing only in the Keychain and on nothing but this server using it. If you ever get suspicious, regenerate the token.
- Any program of your account can read the token without a dialog, because the item trusts `/usr/bin/security` and anything can run it. Reading it from this server's own process through the Security framework would make the item ask before any other program reads it, but the item would then have to be stored again by this binary, and every signature change would ask once more. The server keeps the system tool for that reason.
- Responses are capped at 1 MiB, the performance response at 16 MiB, and redirects are refused. The performance response grows by a day of data every day the account is open; 16 MiB is decades of it, but a response past the cap is refused, not read.
- The line that names the account counts toward the longest result, so a response a few characters under that limit can be refused.
- A day counts as daily data by its shape: a row of `portfolios` with a `date`, or an object whose every key is a day written `YYYYMMDD`. If the API starts sending daily data in another shape, that part is passed through whole until the server learns it.
- An account's name comes from the `name`, `type` and `status` members of the API's account data. Those members were assumed from the API's reference, not read from a live answer in this version.
- Run against the real API and the real Keychain in this version: nothing. Every tool was exercised against invented answers, and the Keychain lookup of `indexa_capital_status` against an item that does not exist. Whether `/usr/bin/security` reads the item from inside the sandbox rests on an earlier check of the real server and was not repeated.

## Licence

MIT.
