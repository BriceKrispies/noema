import CsharpExport.Model
/-!
# Quarry's C# claims, checked against the export (WG-6542)

`corpus/CLAIMS.md` names what the product claims. For each claim that the C# service carries, this module checks the
claim's static facts against the export (declarations and constant values, which a rebuilt service must keep), and
names the runtime part of the claim that the check cannot make: the running service, a seeded database, the native
library loaded through P/Invoke, or a measurement on the machine. A refusal is a named reason, not a pass.

The runtime parts are the acceptance tests of `tests/acceptance/` and the figures of `tests/bench/`; they need the
running services and their databases, which the sandbox does not provide, so they are refused here by name.
-/
namespace CsharpExport.Claims
open CsharpExport

structure Fact where
  what : String
  holds : Bool

structure Claim where
  id : String
  facts : List Fact
  refused : List String

def hasDoc (recs : List Rec) (tag doc : String) : Bool :=
  recs.any fun r => r.tag == tag && unhex (r.toks.getD 0 "") == doc

/-- The value of a constant record (its invariant text), by documentation id. -/
def constValue (recs : List Rec) (doc : String) : Option String :=
  recs.findSome? fun r =>
    if r.tag == "const" && unhex (r.toks.getD 0 "") == doc then some (unhex (r.toks.getD 3 "")) else none

def constIs (recs : List Rec) (doc value : String) : Bool := constValue recs doc == some value

def claimsOf (recs : List Rec) : List Claim :=
  [ { id := "maintenance.rules-run"
      facts := [ ⟨"LaserHoursRule.LimitMinutes is 600", constIs recs "F:Quarry.Rules.LaserHoursRule.LimitMinutes" "600"⟩,
                 ⟨"LaserHoursRule.LaserClass is 3", constIs recs "F:Quarry.Rules.LaserHoursRule.LaserClass" "3"⟩,
                 ⟨"LaserHoursRule.Apply is declared", hasDoc recs "member" "M:Quarry.Rules.LaserHoursRule.Apply(Quarry.Abstractions.IMaintenanceStore)"⟩,
                 ⟨"RetiredToolRule.Apply is declared", hasDoc recs "member" "M:Quarry.Rules.RetiredToolRule.Apply(Quarry.Abstractions.IMaintenanceStore)"⟩ ]
      refused := ["the run itself: the service's maintenance over a seeded database (needs the running service)"] }
  , { id := "maintenance.idempotent"
      facts := []
      refused := ["a second run writes no rows: needs the service and a database it writes to"] }
  , { id := "fees.three-builds-agree"
      facts := [ ⟨"FeeNative.Quote is declared", hasDoc recs "member" "M:Quarry.Service.Native.FeeNative.Quote(System.UInt32,System.UInt32,System.UInt32,System.UInt32)"⟩ ]
      refused := ["the cdylib loaded through P/Invoke, the wasm module and the server over HTTP: a sweep of native results (needs the built libraries and the running service)"] }
  , { id := "fees.ledger-consistent"
      facts := [ ⟨"FeeReports reservations query is a constant", hasDoc recs "const" "F:Quarry.Service.Reports.FeeReports.ReservationsSql"⟩ ]
      refused := ["the fee report's mismatch list and the ledger total: needs the service and the seeded database"] }
  , { id := "reports.utilization-matches"
      facts := [ ⟨"UtilizationReport is declared", hasDoc recs "type" "T:Quarry.Service.Reports.UtilizationReport"⟩ ]
      refused := ["the report's counts against the server's reservations after a booking and a cancellation: needs the running service and the database"] }
  , { id := "perf.read-latency", facts := [], refused := ["measured on this machine: needs the running service and a benchmark run"] }
  , { id := "perf.booking-throughput", facts := [], refused := ["measured on this machine: needs the running service and a benchmark run"] }
  , { id := "perf.contention", facts := [], refused := ["measured on this machine: needs the running service and a benchmark run"] }
  , { id := "perf.fee-quote", facts := [], refused := ["measured on this machine: needs the built libraries and a benchmark run"] }
  , { id := "perf.cold-start", facts := [], refused := ["measured on this machine: needs the running services"] }
  , { id := "web.pages-serve", facts := [], refused := ["the frontend, not the C# service: out of this check"] }
  , { id := "web.widget-fallback", facts := [], refused := ["the frontend, not the C# service: out of this check"] }
  , { id := "web.preview-matches-server", facts := [], refused := ["the frontend, not the C# service: out of this check"] }
  ]

/-- The report of the claims against the export: the lines, and whether every static fact holds. -/
def report (recs : List Rec) : List String × Bool :=
  let cs := claimsOf recs
  let lines := cs.foldr (fun c acc =>
    let bad := c.facts.filter (fun f => !f.holds) |>.map (·.what)
    let held := c.facts.length - bad.length
    let head := s!"claim {c.id}: static {held} of {c.facts.length} hold"
    let badLines := bad.map (fun b => s!"  FAILED {b}")
    let refLines := c.refused.map (fun r => s!"  refused {r}")
    [head] ++ badLines ++ refLines ++ acc) []
  (lines, cs.all fun c => c.facts.all (·.holds))

end CsharpExport.Claims
