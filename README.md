<p align="center">
  <img src="extension/icon.png" width="128" height="128" alt="indexa-capital-mcp icon">
</p>

# indexa-capital-mcp

A local MCP server, written in Swift with **no external dependencies**, that gives Claude
read-only access to your Indexa Capital investment accounts through
`api.indexacapital.com`. The token lives in the macOS Keychain and never leaves your machine
except in the requests to the API. It ships as a Claude extension.

Not affiliated with, endorsed by, or connected to Indexa Capital.

## Tools

| Tool | What it does |
|---|---|
| `indexa_capital_get_user` | Reads the authenticated user's data and the list of their accounts, with their codes. |
| `indexa_capital_get_account` | Reads the basic information of one account: its status and its risk profile. |
| `indexa_capital_get_portfolio` | Reads the current portfolio of one account: its positions and its valuation. |
| `indexa_capital_get_performance` | Reads the performance of one account: returns, volatility and monthly history. Daily data (valuation, cash flows and return index per day) is read only for the days that 'from_date' and 'to_date' select, at most 31 per call, and the projection only when 'projection' is true. |

## Install

### Requirements

- macOS 26 or later, Apple silicon
- Swift 6.0 or later, only to build from source (it comes with Xcode or the Command Line Tools)
- An Indexa Capital account and API token

### Build and install

Releases on GitHub carry the source only, with no package, so you build the package yourself. With Xcode or its command line tools installed, run `./scripts/pack.sh` from the repository folder. It builds the release binary for Apple silicon, signs it and writes `dist/indexa-capital-mcp.mcpb`. Then open `dist/indexa-capital-mcp.mcpb` with Claude Desktop: double-click it, or choose Settings › Extensions › Advanced settings › Install Extension.

### Signing

A binary needs a signature to run on Apple silicon at all. The Swift build leaves one made by the linker, which macOS treats as signed by nobody, so the packaging script always signs the binary again.

Unless told otherwise, it signs ad hoc: a signature with no certificate behind it. That is enough to run the server. This server asks macOS for no permission, so there is no dialog either way, and the token is read by `/usr/bin/security`, not by this binary, so the signature does not affect the Keychain.

A certificate of your own only gives the binary an identity that stays the same across rebuilds: set `MCPB_SIGN_IDENTITY` to its hash before running the script.

### Set up

#### Store the token in the Keychain

Create (or regenerate) your token at indexacapital.com → settings → API. A token that has
passed through a clipboard, a chat or your shell history should be regenerated.

The command below asks for the token in a secure prompt. Do not paste it into the command,
so it never lands in your shell history. `-U` updates the item if it already exists, so
re-running it after regenerating your token replaces it instead of leaving two items the
lookup would pick between:

```bash
security add-generic-password -s indexa-capital-api -a "$USER" -U -w
```

Ask Claude: *"call indexa_capital_get_user"*. It should return your data and the code of each of
your accounts. If it cannot reach the token, the error names the Keychain service to check.

## Known limits

- **The token is not read-only.** Indexa Capital's API accepts `POST` for contributions and
  withdrawals with the same token. This server is the cage that turns it into read-only:
  security depends on the token existing only in the Keychain and on nothing but this
  server using it. If you ever get suspicious, regenerate the token.
- **Responses are capped at 1 MiB, the performance response at 16 MiB, and redirects
  are refused.** The performance response grows by a day of data every day the account
  is open; 16 MiB is decades of it, but a response past the cap is refused, not read.
- **A day counts as daily data by its shape**: a row of `portfolios` with a `date`, or an
  object whose every key is a day written `YYYYMMDD`. If the API starts sending daily
  data in another shape, that part is passed through whole until the server learns it.
- **The selection of performance data has run against invented responses only.** The
  other three tools were last checked against the live API on 2026-11-25. The API is
  Indexa Capital's and can change.

## Development

```bash
swift build
swift test
```

The suite needs no token and touches no account: it runs against an invented token, an
in-memory API, stand-in programs in place of `security`, and `URLProtocol` classes that
answer `*.example.test` hosts in memory. A check against the real API with your real
portfolio is a deliberate, separate step; see `CLAUDE.md`.

## Licence

MIT.
