# Quarry contract

Quarry is a makerspace equipment-booking system. Members reserve tools, pay a fee per reservation, and
maintenance rules log work against tools. It exists to be ingested by Noema (WG-6531), so it is coherent
and runs, and it is also deliberately full of hard cases. This file fixes everything two parts must agree
on. When an area's code and this file disagree, this file is right.

## Directory ownership

| Path | Owner | Contents |
|---|---|---|
| `Cargo.toml`, `Cargo.lock`, `.cargo/`, `server/`, `crates/` | Rust | Cargo workspace: the server, the fee crate, a macro crate |
| `dotnet/` | C# | solution, service, rules assembly, source generator, `nuget.config` |
| `web/` (except `web/src/generated/`) | Web | HTML, CSS, TS, JS, vendored libraries, assets |
| `web/src/generated/` | Rust (generated) | written by `server/build.rs`; committed |
| `db/` (except `db/schema.sql`), `tools/`, `scripts/`, `config/` | Data | migrations, seeds, scripts, configuration |
| `db/schema.sql`, `CONTRACT.md`, `README.md`, `.gitattributes` | coordinator | change only through the coordinator |
| `scenarios/` | everyone | one file per scenario, file name prefixed by area (see below) |

Do not edit another area's files. If you need a change there, write it in your report.

## Toolchain (offline only: nothing is downloaded)

| Tool | Version | Notes |
|---|---|---|
| rustc / cargo | 1.96.0, host `x86_64-pc-windows-gnu` | targets installed: `wasm32-unknown-unknown`. Always `--offline`; crates come from the local registry cache (`~/.cargo/registry`). Cached crates include axum 0.8.9, tokio 1.54.1, rusqlite 0.32.1 / 0.41.x (`bundled`), serde 1.0.228, serde_json 1.0.154, tower-http 0.6.11. |
| MinGW gcc | 13.2.0 | compiles bundled SQLite through the `cc` crate |
| .NET SDK | 10.0.204, target `net10.0` | NuGet resolves from the global packages folder only (`dotnet/nuget.config` clears every remote source). Cached: Dapper 2.1.66, Microsoft.Data.Sqlite 10.0.6, Newtonsoft.Json 13.0.3, Microsoft.CodeAnalysis.CSharp 4.11.0 to 5.3.0 |
| tsc | 5.0.2 (global) | no `npm install`; the frontend has no bundler and no node_modules |
| node | 24.15.0 | used for scripts only |
| sqlite3 CLI | 3.44.4 | |
| python | 3.10.6 | `tools/` scripts, standard library only |

## Database

`db/schema.sql` is the only definition of the tables. Every service opens the file named by the
environment variable `QUARRY_DB` (default `./quarry.db` relative to the working directory). Seeds and
migrations (Data) bring a fresh database to a known state; `scripts/` creates it.

### Settings keys (table `settings`, every value is text)

| Key | Value in the seed | Read by |
|---|---|---|
| `app.title` | `Quarry` | server templates, frontend |
| `ui.widgets.default` | `basic-card` | frontend: the widget module used when `tools.widget` is NULL |
| `maintenance.rules` | `Quarry.Rules.LaserHoursRule, Quarry.Rules;Quarry.Rules.RetiredToolRule, Quarry.Rules` | C#: `;`-separated assembly-qualified type names, resolved by reflection |
| `fees.weekend_days` | `6,0` | frontend: JavaScript `Date.getDay()` numbers that set flag bit 0 |
| `feature.flags` | `{"wasmQuote":true,"legacyQuote":true}` | frontend; the server echoes it |

## Fee rule (one rule, three builds of it, one wrong copy)

Inputs: `tool_class`, `minutes`, `tier`, `flags`. Output: cents as a signed 64-bit integer, or a negative
error code. All arithmetic is integer; every division rounds toward zero (the values are never negative).

Checks, in this order:

1. `minutes` must be in 1..=1440, else **-1**.
2. `tool_class` gives the base cents per started 15 minutes: 0 → 25, 1 → 75, 2 → 200, 3 → 350; any other value → **-2**.
3. `tier` gives a discount percent: 0 → 0, 1 → 10, 2 → 25; any other value → **-3**.
4. `flags` may only use bits 0 (weekend) and 1 (waived); any other bit set → **-4**.

Then:

```
units    = ceil(minutes / 15)
subtotal = units * base
if flags & 2: return 0
if flags & 1: subtotal = subtotal * 120 / 100
total    = subtotal * (100 - discount) / 100
```

Fee table (every build must give exactly these):

| class | minutes | tier | flags | cents |
|---|---|---|---|---|
| 0 | 15 | 0 | 0 | 25 |
| 1 | 16 | 0 | 0 | 150 |
| 2 | 60 | 1 | 0 | 720 |
| 3 | 90 | 2 | 1 | 1890 |
| 1 | 45 | 1 | 1 | 243 |
| 0 | 1440 | 2 | 0 | 1800 |
| 2 | 10 | 0 | 2 | 0 |
| 1 | 7 | 1 | 1 | 81 |
| 0 | 15 | 2 | 0 | 18 |
| 1 | 15 | 2 | 1 | 67 |
| 0 | 0 | 0 | 0 | -1 |
| 3 | 1441 | 0 | 0 | -1 |
| 7 | 15 | 0 | 0 | -2 |
| 0 | 15 | 5 | 0 | -3 |
| 0 | 15 | 0 | 4 | -4 |

The fee crate `crates/fees` (Rust) is built three ways from one source: an rlib used by the server, a
`cdylib` with the C ABI below used by C#, and `wasm32-unknown-unknown` used by the browser.

**The wrong copy.** The frontend also carries a legacy JavaScript re-implementation (`feature.flags.legacyQuote`)
with exactly this formula, kept on purpose:

```js
Math.round(Math.ceil(minutes / 15) * base * (weekend ? 1.2 : 1) * (1 - discount / 100))
```

It agrees with the rule on most inputs and differs on some (for example class 0, 15 minutes, tier 2 gives
19 instead of 18). Which inputs differ is measured, not listed here.

### C ABI of the cdylib (`quarry_fees.dll`)

```c
int64_t     quarry_fee_quote(uint32_t tool_class, uint32_t minutes, uint32_t tier, uint32_t flags);
const char *quarry_fee_version(void);   /* static, NUL-terminated: "quarry-fees 1.0.0" */
size_t      quarry_fee_explain(uint32_t tool_class, uint32_t minutes, uint32_t tier, uint32_t flags,
                               uint8_t *buf, size_t len);
            /* writes a UTF-8 one-line explanation (no NUL), at most len bytes; returns the full length */
```

C# finds the library through `NativeLibrary.SetDllImportResolver`, using the path in the environment
variable `QUARRY_FEE_LIB` (no default: if it is unset, fee endpoints answer 503).

### wasm exports (`quarry_fees.wasm`, no wasm-bindgen)

`quarry_fee_quote(i32, i32, i32, i32) -> i64` (a JavaScript BigInt on the JS side), `quarry_fee_explain(i32 x4, ptr, len) -> i32`,
`quarry_alloc(len) -> ptr`, `quarry_free(ptr, len)`, and the exported `memory`. The JS loader is hand-written.
`scripts/` copies the built module to `web/wasm/quarry_fees.wasm` (a build output, git-ignored).

## Rust server (`http://127.0.0.1:7410`)

Environment: `QUARRY_DB`, `QUARRY_WEB_ROOT` (default `web`, relative to the working directory), `QUARRY_PORT` (default 7410).

| Method and path | Answer |
|---|---|
| `GET /api/health` | `{"ok":true,"service":"server","feeVersion":"quarry-fees 1.0.0"}` |
| `GET /api/tools` | `Tool[]` of tools not retired, ordered by id |
| `GET /api/tools/{id}` | `Tool`, or 404 `ApiError` |
| `GET /api/members/{id}` | `Member` (`prefs` is the parsed `prefs_json`), or 404 |
| `GET /api/reservations?member={id}` | `Reservation[]` of that member, ordered by id |
| `POST /api/reservations` | body `NewReservation`; `minutes` is the whole minutes from `startsAt` to `endsAt`, rounded up; the fee uses the member's tier, the tool's class and the body's `flags` (trusted as sent). 201 `Reservation` and a `fee_ledger` row with source `server`; a negative fee is 422 `ApiError` with `code` the fee error |
| `POST /api/reservations/{id}/cancel` | 200 `Reservation` with `cancelled: true` (the database trigger writes the refund) |
| `GET /api/quote?class=&minutes=&tier=&flags=` | `{"feeCents":n}`, or 422 `ApiError` |
| `GET /api/settings` | an object of every setting, key to text value |
| `GET /pages/{name}` | `server/templates/{name}.html` rendered by the server's own placeholder substitution, with a `<script type="application/json" id="bootstrap">` holding settings and the tool list |
| `GET /` | redirect to `/app/index.html` |
| `GET /app/*` | static files from `QUARRY_WEB_ROOT` |

JSON uses the camelCase names of `web/src/generated/api-types.ts`. `server/build.rs` generates that file
from the Rust types and must reproduce the committed bytes exactly.

## C# service (`http://127.0.0.1:7411`)

Environment: `QUARRY_DB`, `QUARRY_FEE_LIB`, `QUARRY_RULES_DIR` (directory holding `Quarry.Rules.dll`), `QUARRY_DOTNET_PORT` (default 7411).

| Method and path | Answer |
|---|---|
| `GET /health` | `{"ok":true,"service":"dotnet","feeVersion":<quarry_fee_version()>}` |
| `GET /quote?class=&minutes=&tier=&flags=` | same answer as the Rust server's `/api/quote`, computed through P/Invoke |
| `GET /reports/utilization` | `[{"toolId","name","reservations","minutes"}]` over reservations not cancelled, ordered by toolId |
| `GET /reports/fees/{memberId}` | `{"memberId","ledgerTotalCents","recomputedCents","mismatches":[reservationId...]}`: the ledger sum against fees recomputed through P/Invoke for that member's reservations that are not cancelled |
| `POST /maintenance/run` | runs every rule in `maintenance.rules`, each writing `maintenance_logs` rows; answers `[{"rule","written"}]` |

## Build outputs (names every script relies on)

All paths are relative to `corpus/`. The Cargo workspace root is `corpus/`, so its target is `corpus/target/`.

| Output | Path after a build |
|---|---|
| Rust server binary (package `quarry-server`) | `target/debug/quarry-server.exe` |
| fee cdylib (package `quarry-fees`, lib name `quarry_fees`) | `target/debug/quarry_fees.dll` |
| fee wasm | `target/wasm32-unknown-unknown/release/quarry_fees.wasm`, copied to `web/wasm/quarry_fees.wasm` |
| C# service (project `dotnet/Quarry.Service`) | `dotnet/Quarry.Service/bin/Debug/net10.0/Quarry.Service.dll` (run with `dotnet <dll>`) |
| C# rules (project `dotnet/Quarry.Rules`, not referenced by the service) | `dotnet/Quarry.Rules/bin/Debug/net10.0/Quarry.Rules.dll` |
| compiled frontend | `web/dist/` (from `tsc -p web/tsconfig.json`) |

The frontend pages call the C# service from the Rust server's origin, so the C# service allows any
origin through CORS (on purpose).

### Widget names

`tools.widget` and `ui.widgets.default` name frontend modules `web/src/widgets/<name>.ts`. The web area
provides `basic-card`, `laser-panel` and `heavy-gauge`. The seed uses those, NULL (falls back to the
default) and `ghost-widget`, which does not exist (the frontend must fall back and log it).

## Scenarios

Every hard case is registered as one JSON file in `scenarios/`, named `<area>-<slug>.json` where area is
`rust`, `dotnet`, `web` or `data`; a scenario that spans languages is named `cross-<your area>-<slug>.json`. Contents:

```json
{
  "slug": "rust-build-rs-writes-into-web-tree",
  "title": "build.rs writes a TypeScript file into the frontend tree",
  "languages": ["rust", "typescript"],
  "files": ["server/build.rs", "web/src/generated/api-types.ts"],
  "category": "codegen",
  "runtimeOnly": false,
  "intentionalBadPractice": true,
  "whyHard": "One or two sentences: what an ingestor has to get right here, and what goes wrong if it does not."
}
```

`category` is one of `codegen`, `runtime-resolution`, `ffi`, `embedding`, `macro`, `reflection`, `dynamic-eval`,
`bytes`, `config-driven`, `build`, `bad-practice`, `concurrency`, `numeric`, `third-party`, `cross-language`.
`files` are paths relative to `corpus/`, and every one must exist.
