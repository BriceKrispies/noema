# Quarry: what the product claims

Each claim is something a user of Quarry relies on. Each has one acceptance test in `tests/acceptance/`,
named after the claim's id. Each measured claim also has a figure that `tests/bench/` records on every run.
The rules behind the claims are in `CONTRACT.md` ("Product behaviour", "Fee rule"). A Noema ingestion is
judged against these: the rebuilt Quarry must make the same claims true, with the same results.

The tests are black-box: they talk to the running services over HTTP, to the built fee library, and to
the database file, and they import no code from the areas they test. Every run starts from a fresh seeded
database in a new run directory.

## Booking

| Id | Claim |
|---|---|
| `booking.create` | A member can book a free tool; the answer is 201 with the stored reservation, its minutes rounded up, and its fee as the fee rule gives it. |
| `booking.no-overlap` | A tool is never booked twice for overlapping time; touching end and start times are allowed. |
| `booking.concurrent-one-wins` | When 20 requests book the same slot at the same time, exactly one gets 201 and the others 409 code -10, and the database holds one reservation for it. |
| `booking.retired-refused` | A retired tool cannot be booked (409 code -11). |
| `booking.quota` | A member cannot hold more active reservations than the tier allows (3, 5, 10); cancelling one frees a place. |
| `booking.validation` | Malformed timestamps, an end not after the start, unknown tools or members, and bad fee inputs are refused with the status and code of the contract's refusal table, in that table's order. |
| `booking.cancel-refunds` | Cancelling writes a refund equal to the fee, so the member's balance returns to its value before the booking; cancelling twice is 409 code -13. |
| `booking.availability` | Availability lists exactly the 15-minute slots of the day that no active reservation overlaps, and a booking or a cancellation changes it accordingly. |

## Fees

| Id | Claim |
|---|---|
| `fees.table` | The server's quote endpoint gives every row of the contract's fee table. |
| `fees.three-builds-agree` | The cdylib (loaded directly) and the wasm module give identical results on the whole sweep (classes 0-4, tiers 0-3, flags 0-4, minutes 0-1441); the server (rlib, over HTTP) and the C# service (cdylib through P/Invoke, over HTTP) agree with them on the fee table and on a fixed sample of 2,000 sweep points. |
| `fees.legacy-divergence` | On the inputs where the frontend uses it (classes 0-3, tiers 0-2, flags 0-1, minutes 1-1440: 34,560 points), the legacy JavaScript formula differs from the rule on exactly the committed set `tests/acceptance/expected/legacy-divergence.json` (5,040 points when it was recorded), which includes class 0, 15 minutes, tier 2, flags 0. The set changes only when one of the two formulas changes. |
| `fees.ledger-consistent` | For every member except member 4, the C# fee report finds no mismatches, and the ledger total equals the recomputed fees minus refunds. Member 4 shows exactly the seeded mismatch. |

## Reports and maintenance

| Id | Claim |
|---|---|
| `reports.utilization-matches` | The C# utilization report's counts and minutes per tool equal those computed from the server's reservations, including just after a booking and a cancellation. |
| `maintenance.rules-run` | Running maintenance logs every class-3 tool over 600 reserved minutes and every retired tool with active reservations, each attributed to the rule's type name. |
| `maintenance.idempotent` | A second maintenance run on the same day writes no rows. |

## Frontend

| Id | Claim |
|---|---|
| `web.pages-serve` | `/`, `/app/index.html`, `/app/tool.html`, `/app/admin.html` and `/pages/dashboard` answer 200; the dashboard's bootstrap JSON parses and holds the settings and the tool list. |
| `web.widget-fallback` | Every tool's widget name resolves to a module; `ghost-widget` and NULL fall back to `ui.widgets.default` (tested on the compiled `resolveWidgetName` of `web/dist/widgets/load.js`, run in node). |
| `web.preview-matches-server` | The frontend's compiled fee preview module (`web/dist/fees/wasm-quote.js`, wasm path), run in node, gives the server's quote for the fee table's inputs. |

## Measured

Recorded by `tests/bench/` in `out/bench-<timestamp>/bench.json` on every run, with the machine and the build:

| Id | Figure | Budget on this machine |
|---|---|---|
| `perf.read-latency` | p50, p95 and p99 of `GET /api/tools` and `GET /api/tools/{id}/availability` over 1,000 sequential requests | p95 under 20 ms |
| `perf.booking-throughput` | bookings per second over 500 sequential successful bookings on distinct slots | at least 100 per second |
| `perf.contention` | wall time and outcome counts for the 20-way concurrent booking | exactly one winner |
| `perf.fee-quote` | quotes per second over the full sweep for each of the three builds (in-process for the cdylib and wasm, over HTTP for the server) | recorded, no budget |
| `perf.cold-start` | time from process start to a healthy `/api/health` and `/health` | recorded, no budget |

A budget that is missed is a failed claim, not a reason to change the budget.
