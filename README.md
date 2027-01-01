# Arcadia API exploit kit

Portable copy of the working files from the Arcadia (arcadia.idles.online) API exploration.
Everything is relative to this folder (`$PSScriptRoot`), so it runs from any path.

## Run

Scripts are blocked by default PowerShell execution policy. Run with:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\req.ps1 -method POST -path "/api/sync" -body '{"tab":"<tab>"}'

## Multi-account bot (current setup)

One hidden `bot.ps1` process per account, each with its own cookie, tab token and log:

- `botlib.ps1` — `$Base`, `$script:Root`, `Get-Tag` (email → filename tag), `New-TabToken`, `Sign-In`.
  `Sign-In` uses per-call `[Guid]` temp files (concurrent sign-ins used to share one temp file and all
  get the same session token — that was the "all accounts fight over one tab / 409 other_tab" bug),
  then verifies the cookie via `GET /api/me` and fails loudly with `$script:SignInError`
  (e.g. `Invalid email or password`).
- `accountlib.ps1` — `Start-Account`, `Stop-Account` (writes `stop_<tag>.txt`), `Get-Accounts`,
  `Save-Accounts`, `Get-BotProcess`.
- `accounts.json` — email / password / `main` / `enabled` / `note`. Only `enabled` accounts are started
  by `multi.ps1` and the GUI's "Start all enabled".
- `multi.ps1` — command-line launcher: `.\multi.ps1 -Fresh` signs in and starts all enabled accounts;
  `-Email a@x.com` starts one; `-Loop N` runs N loop iterations then exits for testing.
- `gui.ps1` — WinForms control panel: account list with live running/stopped status, per-account and
  all-accounts start/stop, add/remove account, `Enabled` checkbox, and a log tail for the selected account.
- `logs\<tag>.log` is the source of truth; `logs\<tag>.out.txt` / `.err.txt` capture the bot's console.

Run the GUI (STA is required for WinForms):

    powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\gui.ps1

Runtime dirs: `cookies\` (per-account cookie), `tabs\` (per-account tab token), `logs\`.

## Credentials / state

- `arcadia_cookie.txt` — `__Secure-better-auth.session_token=...`. Account harismian21@gmail.com.
  This is a live session cookie; it will expire.
- `tab.txt` — the current tab id (`26dcb8db7fd05b65c8835166`). **A live browser client
  owns this tab** — it plays the account and steals the tab, giving `bad_tab` / `other_tab`.
  Close the browser tab before running anything, then `POST /api/claim` to re-bind.

## Request rules

- POST JSON with `curl.exe` via `--data-binary @file`; include `"tab"` in every /api body, plus `x-arcadia-lang: en`.
- Only Windows PowerShell 5.1 (no `?:`). `$r.error` works on `ConvertFrom-Json` output, not raw strings.
- Errors seen: `bad_action` (bad payload shape), `bad_tab` / `other_tab` (tab stolen by live client),
  `slow_down` (rate limiter), `bad_price`, `unknown_listing`, `not_available`, `resale_lock`, `in_squad`,
  `last_creature`, `tamer_level`, `too_many_listings`, `license_off`.
- Act payload shape: `{"tab":T,"action":{"type":"...", ...}}`.
- `shop/ether` shape: `{"tab":T,"action":<the act object that lacked Ether>,"max":<missing ether>}`.
  `action` is an object, NOT a package id string. Success returns a save echo + `"result":{"crystals":0}`.

## Key findings

- Save is fully server-authoritative: injected `save`/`rev`/`coins`/`crystals`/`ropes` are ignored
  (top level, inside `action`, and via `/api/sync`).
- Market buy is serialized server-side — 6 parallel buys on one listing → exactly 1 success, 1 charge.
- Market list price range: ether `[1000*(rank+1)^2*stage, 1e9]`; crystals `[Ve(c), 2000]` (Ve clamped 10..2000,
  ceil to multiple of 5). Non-integer or out of range → `bad_price`; non-numeric → `bad_action`.
- Listing removes the creature from `save.creatures`; cancelling returns it with a NEW id (same `uid`),
  `status:"cancelled"` stays visible in `GET /api/market?tab=all&page=1` → `mine`.
- `pass/levels n` and `buy_ropes`/`buy_drops count` must be positive integers, else `bad_action`.
- **Release** = `POST /api/act` `{"tab":T,"action":{"type":"release","id":<creatureId>}}`
  (found in `creature-CeLvt_A5.js`). Grants Ether. No confirmation step.
  **Release ignores `resale_lock` / `boughtAt`** — unlike `market/list`, which rejects market-bought
  creatures for 3 days (2592e5 ms). So `boughtAt` only blocks relisting, not releasing.
- Release can be blocked by `in_squad` and `last_creature`.

## Files

- `arcadia_js/` — downloaded game bundles. `state-VF9bEoOr.js` (action types, constants, ranks),
  `index-BZhIOLuj.js` (UI call sites, `shopEther`), `api-ClKqmFYZ.js` (API wrappers),
  `market-DA597cWX.js` (price validation), `creature-CeLvt_A5.js` (creature panel, `release`),
  `shop-C3VJov9z.js`, `bag-igR9OIfg.js`.
- Scripts: `bot.ps1` (bot loop), `botlib.ps1`, `accountlib.ps1`, `multi.ps1`, `gui.ps1`.
  Older exploration scripts: `req.ps1`, `batch.ps1`, `ca.ps1`, `loop.ps1`, `seq.ps1`, `race.ps1`,
  `race2.ps1`, `codes.ps1`, `d2.ps1`.
- Dumps: scratch request/response JSON at the top level (`a.json`, `b.json`, `sync.json`, `me.json`,
  `signin.json`, `signin_headers.txt`, `node_*.txt`, `ps_*.txt`, …) from the exploration phase.

## Session log (this machine)

- Probed: race/parallelism, payload injection, integer edges, market list/buy/cancel edges, `shop/ether` shape.
- **Released 33 creatures** under B rank (rank <= 3) that were not in the squad; bag went 48 → 14.
  Remaining 14: squad (2, 41, 9), rank >= 4 (B and up), plus none locked.
- Unfinished: `shop/ether` `max` edge sweep (-1, 0, 1, 1.5, 1e9, `"5"`, null, omitted) — blocked by
  `bad_tab`/`slow_down` from the live client. Also open: `pass/claim all:true` save diff, `buy_drops`
  body shape, offers ids for `/api/offers/take`, arena rival enumeration (`/api/arena/:e`).
