import SqlDialect.Dump
import SqlDialect.Seeds
import SqlDialect.Ini
/-!
# The rows the seed loader computes (WG-6552)

`corpus/tools/seed.py` computes, rather than reads, the reservations' fees, the fee ledger, the audit rows the loader
writes for seed photos, and the rows the cancellation trigger writes. This module recomputes them from the seed files,
the fee rule of `corpus/CONTRACT.md` and the `[fees]` section of `corpus/config/quarry.ini`, and the dump's rows must
equal them exactly (ids, order and values; no column is masked).

The clock is an input: every `strftime('now')` in the corpus SQL is the recorded clock of the oracle (`clock.txt`),
so the loader's and the trigger's timestamps are that value, in the format `%Y-%m-%dT%H:%M:%SZ`.
-/
namespace SqlDialect.Loader
open SqlDialect.Dump SqlDialect.Seeds

def iv (n : Int) : Value := .int (toString n)
def tv (s : String) : Value := .text (hexOf s.toUTF8.toList)

/-- A seed file's header and records. -/
def split (text : String) : List String × List (List String) :=
  match csvRows text with
  | h :: rs => (h, rs)
  | [] => ([], [])

/-- A field of a record by the header's name, when the header has it. -/
def fieldOf (h r : List String) (name : String) : Option String :=
  match h.findIdx? (· == name) with
  | some i => r[i]?
  | none => none

/-- The members of a seed file as (id, tier, handle); a record without them is left out. -/
def membersOf (text : String) : List (Nat × Nat × String) :=
  let (h, rs) := split text
  rs.filterMap fun r => do
    let id ← (fieldOf h r "id").bind String.toNat?
    let tier ← (fieldOf h r "tier").bind String.toNat?
    let handle ← fieldOf h r "handle"
    pure (id, tier, handle)

/-- The tools of the tools seed file as (id, tool class, photo file or ""). -/
def toolsOf (text : String) : List (Nat × Nat × String) :=
  let (h, rs) := split text
  rs.filterMap fun r => do
    let id ← (fieldOf h r "id").bind String.toNat?
    let cls ← (fieldOf h r "tool_class").bind String.toNat?
    pure (id, cls, (fieldOf h r "photo").getD "")

/-- The distinct photo files of the tools, in tools order (empty photo fields are left out). -/
def photoFiles (tools : List (Nat × Nat × String)) : List String :=
  (tools.map (·.2.2)).filter (fun p => !p.isEmpty) |>.eraseDups

/-- The base cents per started 15 minutes of a tool class (`CONTRACT.md`). -/
def baseCents : Nat → Option Nat
  | 0 => some 25
  | 1 => some 75
  | 2 => some 200
  | 3 => some 350
  | _ => none

/-- The discount percent of a tier. -/
def discountPct : Nat → Option Nat
  | 0 => some 0
  | 1 => some 10
  | 2 => some 25
  | _ => none

/-- The fee rule of `corpus/CONTRACT.md`: cents, or none where the rule gives a negative error. -/
def feeQuote (cls minutes tier flags : Nat) : Option Nat :=
  if minutes < 1 || 1440 < minutes then none
  else if flags / 4 != 0 then none
  else
    match baseCents cls, discountPct tier with
    | some base, some disc =>
      if flags % 4 / 2 == 1 then some 0
      else
        let sub := ((minutes + 14) / 15) * base
        let sub := if flags % 2 == 1 then sub * 120 / 100 else sub
        some (sub * (100 - disc) / 100)
    | _, _ => none

/-- The mismatch the corpus deliberately books: reservation `mismatchRes` is booked `mismatchCents` below its fee,
and its member must be `marta` (the loader refuses otherwise). -/
structure Mismatch where
  res : Nat
  cents : Nat

/-- The rows the loader writes for a seed, by table: reservations, fee ledger, and the audit rows it adds after the
audit seed file (seed photos, then the trigger's rows for cancelled reservations). `members` is (id, tier, handle);
`tools` is (id, tool class, photo file); `photos` maps a photo file to its SHA-256 in lower-case hex. -/
def derive (clockAt : String) (mm : Mismatch) (members : List (Nat × Nat × String))
    (tools : List (Nat × Nat × String)) (photos : List (String × String))
    (auditSeed : List (List Value)) (resH : List String) (resRows : List (List String)) :
    Option (List (List Value) × List (List Value) × List (List Value)) := do
  -- audit: the seed's rows, then one row per seed photo (tools order); the next id is max + 1
  let maxAudit := auditSeed.foldl (fun m r => match r with
    | v :: _ => max m ((v.int?).getD 0).toNat
    | [] => m) 0
  let photoRows ← (tools.filter fun (_, _, p) => !p.isEmpty).mapM fun (tid, _, file) => do
    let sha ← (photos.lookup file)
    pure (file, sha, tid)
  let assets := photoRows.zipIdx.map fun ((file, sha, tid), i) =>
    [iv (maxAudit + 1 + i), tv clockAt, tv "seed.asset",
     tv ("{\"file\": \"" ++ file ++ "\", \"sha256\": \"" ++ sha ++ "\", \"tool\": " ++ toString tid ++ "}")]
  let audit0 := auditSeed ++ assets
  -- reservations, in file order: each row, its server ledger row, and for a cancelled one the trigger's rows
  let mut resv : List (List Value) := []
  let mut ledger : List (List Value) := []
  let mut audit : List (List Value) := audit0
  let mut nextAudit := maxAudit + 1 + photoRows.length
  for r in resRows do
    let f (n : String) : Option String := fieldOf resH r n
    let num (n : String) : Option Nat := (f n).bind String.toNat?
    let id ← num "id"
    let tool ← num "tool_id"
    let member ← num "member_id"
    let minutes ← num "minutes"
    let flags ← num "flags"
    let cancelled ← num "cancelled"
    let starts ← f "starts_at"
    let ends ← f "ends_at"
    let booked ← f "booked_at"
    let (_, cls, _) ← tools.find? (fun (t, _, _) => t == tool)
    let (_, tier, handle) ← members.find? (fun (m, _, _) => m == member)
    let fee ← feeQuote cls minutes tier flags
    let amount ← if id == mm.res then
        if handle == "marta" && fee ≥ mm.cents then some (fee - mm.cents) else none
      else some fee
    resv := resv ++ [[iv id, iv tool, iv member, tv starts, tv ends, iv minutes, iv flags, iv fee,
      iv (if cancelled == 0 then 0 else 1)]]
    ledger := ledger ++ [[iv (ledger.length + 1), iv id, iv member, iv amount, tv booked, tv "server"]]
    if cancelled != 0 then
      ledger := ledger ++ [[iv (ledger.length + 1), iv id, iv member, iv (-(fee : Int)), tv clockAt, tv "trigger"]]
      audit := audit ++ [[iv nextAudit, tv clockAt, tv "reservation.cancelled",
        tv ("{\"id\":" ++ toString id ++ ",\"refund\":" ++ toString fee ++ "}")]]
      nextAudit := nextAudit + 1
  return (resv, ledger, audit)

end SqlDialect.Loader
