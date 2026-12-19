import NoemaShell.Telemetry
import Noema.Query.Datalog.Base

/-! A language-independent source of Datalog facts. The catalog is data, never a
command. Only numeric selectors computed here become request or response paths.
A missing partition cannot prove absence, including inside negation and aggregates. -/
namespace NoemaShell.Demand
open Noema.Query.Datalog

structure ColumnSpec where
  name : String
  arity : Nat
  /-- One-based partition column. Zero means this relation cannot prune keys. -/
  key : Nat
  deriving Lean.FromJson

structure Family where
  partitioned : Bool
  relations : Array ColumnSpec
  deriving Lean.FromJson

structure Catalog where
  schema : String
  snapshot : String
  producer : String
  keys : Array String
  groups : Array Family
  deriving Lean.FromJson

private def simpleAtom : Simple → Option Atom
  | .pos a | .neg a => some a
  | .cmp .. => none

/-- Use the same prepared program as evaluation. Every rule is evaluated, even
if a head is never displayed. An open occurrence dominates any bound occurrence. -/
private def atoms (p : Program) : List Atom :=
  p.queries.map (·.atom) ++ p.rules.flatMap fun r => r.body.flatMap fun
    | .simple s => (simpleAtom s).toList
    | .agg _ _ _ body => body.filterMap simpleAtom

structure Ticket where
  group : Nat
  index : Nat
  deriving Inhabited

def Ticket.id (t : Ticket) : String := s!"{t.group}-{t.index}"

private def plan (c : Catalog) (p : Program) (scopes : List String) : Except String (Array Ticket) := do
  unless c.schema == "noema.demand.v1" && !c.snapshot.isEmpty && !c.producer.isEmpty do
    throw "invalid demand catalog"
  let mut lookup : Std.HashMap String Nat := {}
  for i in [:c.keys.size] do
    let key := c.keys[i]!
    if key.isEmpty || lookup.contains key then throw "invalid or duplicate demand key"
    lookup := lookup.insert key i
  let mut selected : Std.HashSet Nat := {}
  for scope in scopes do
    let some i := lookup.get? scope | throw s!"unknown demand scope: {scope}"
    selected := selected.insert i
  let mut names : Std.HashMap String (Nat × ColumnSpec) := {}
  for g in [:c.groups.size] do
    let some family := c.groups[g]? | throw "missing demand family"
    if family.relations.isEmpty then throw "empty demand family"
    for spec in family.relations do
      unless spec.name.startsWith "preview_" && spec.name != "preview_batch" &&
          !names.contains spec.name && spec.arity > 0 && spec.key ≤ spec.arity &&
          (family.partitioned || spec.key == 0) do throw s!"invalid demand relation {spec.name}"
      names := names.insert spec.name (g,spec)
  for r in p.rules do
    if r.head.pred.startsWith "preview_" then throw "reserved demand relation"
  let mut all : Std.HashSet Nat := {}
  let mut exact : Std.HashSet (Nat × Nat) := {}
  for atom in atoms p do
    if !atom.pred.startsWith "preview_" then continue
    let some (g,spec) := names.get? atom.pred | throw s!"unknown demand relation: {atom.pred}"
    unless atom.args.length == spec.arity do throw s!"wrong demand arity for {atom.pred}"
    if spec.key > 0 then
      if let some (.val (.str key)) := atom.args[spec.key - 1]? then
        let some i := lookup.get? key | throw s!"unknown demand scope: {key}"
        if !scopes.isEmpty && !selected.contains i then throw s!"outside selected demand scopes: {key}"
        exact := exact.insert (g,i)
        continue
    all := all.insert g
  let mut tickets := #[]
  for g in [:c.groups.size] do
    let some family := c.groups[g]? | throw "missing demand family"
    for i in [:(if family.partitioned then c.keys.size else 1)] do
      if family.partitioned && !scopes.isEmpty && !selected.contains i then continue
      if all.contains g || exact.contains (g,i) then
        tickets := tickets.push (Ticket.mk g i)
  return tickets

private def json (file : System.FilePath) : IO Lean.Json := do
  IO.ofExcept (Lean.Json.parse (← IO.FS.readFile file))

private def checkState (dir : System.FilePath) (c : Catalog) : IO Bool := do
  let state ← json (dir / "status.json")
  unless (← IO.ofExcept (state.getObjValAs? String "snapshot")) == c.snapshot &&
      (← IO.ofExcept (state.getObjValAs? String "producer")) == c.producer do
    throw (IO.userError "demand snapshot changed")
  match ← IO.ofExcept (state.getObjValAs? String "state") with
  | "serving" | "checked-inputs" => return true
  | "closed" => return false
  | _ => throw (IO.userError "demand source failed or unavailable")

private def receive (dir : System.FilePath) (c : Catalog) (tickets : Array Ticket) (deadline : Nat) : IO Unit := do
  let mut pending := #[]
  for ticket in tickets do
    unless ← (dir / "blocks" / (ticket.id ++ ".json")).pathExists do
      pending := pending.push ticket.id
  Telemetry.count "demand.hits" (tickets.size - pending.size)
  Telemetry.count "demand.misses" pending.size
  if pending.isEmpty then return
  if ← checkState dir c then
    for id in pending do
      -- Idempotent, zero-byte requests. Concurrent readers can ask for the same block.
      try
        let _ ← IO.FS.Handle.mk (dir / "requests" / id) .writeNew
      catch e =>
        match e with
        | .alreadyExists .. => pure ()
        | _ => throw e
  for id in pending do
    let file := dir / "blocks" / (id ++ ".json")
    while !(← file.pathExists) do
      unless ← checkState dir c do
        if ← file.pathExists then break
        throw (IO.userError s!"source closed before materializing {id}")
      if (← IO.monoMsNow) ≥ deadline then throw (IO.userError s!"demand timed out waiting for {id}")
      IO.sleep 10

def load (dir : System.FilePath) (p : Program) (scopes : List String) (timeout : Nat) :
    IO (List (String × Rel)) := do
  let deadline := (← IO.monoMsNow) + timeout
  let catalog := dir / "catalog.json"
  -- A caller can start while the compiler is still opening its snapshot.
  while !(← catalog.pathExists) do
    let state ← json (dir / "status.json")
    let phase ← IO.ofExcept (state.getObjValAs? String "state")
    unless phase == "opening" || phase == "serving" do
      throw (IO.userError "demand source did not open")
    if (← IO.monoMsNow) ≥ deadline then throw (IO.userError "demand catalog timed out")
    IO.sleep 10
  let c : Catalog ← IO.ofExcept (Lean.fromJson? (← json catalog))
  let _ ← checkState dir c
  let tickets ← IO.ofExcept (plan c p scopes)
  Telemetry.count "demand.blocks" tickets.size
  Telemetry.span "wait.demand" (receive dir c tickets deadline)
  let mut base : Std.HashMap String Rel := {}
  for family in c.groups do
    for spec in family.relations do base := base.insert spec.name #[]
  for ticket in tickets do
    let doc ← json (dir / "blocks" / (ticket.id ++ ".json"))
    let field := fun name => IO.ofExcept (doc.getObjValAs? String name)
    unless (← field "schema") == "noema.demand.block.v1" && (← field "snapshot") == c.snapshot &&
        (← field "producer") == c.producer && (← field "id") == ticket.id do
      throw (IO.userError "wrong demand block identity")
    let some family := c.groups[ticket.group]? | throw (IO.userError "missing demand family")
    let key := if family.partitioned then c.keys[ticket.index]! else ""
    unless (← field "scope") == key do throw (IO.userError "wrong demand scope")
    let data ← IO.ofExcept (doc.getObjValAs? (Array Lean.Json) "relations")
    unless data.size == family.relations.size do throw (IO.userError "incomplete demand block")
    for entry in data, spec in family.relations do
      unless (← IO.ofExcept (entry.getObjValAs? String "name")) == spec.name &&
          (← IO.ofExcept (entry.getObjValAs? Nat "arity")) == spec.arity do
        throw (IO.userError "wrong demand relation")
      let mut rows := base.getD spec.name #[]
      base := base.erase spec.name
      for row in (← IO.ofExcept (entry.getObjValAs? (Array (Array Lean.Json)) "rows")) do
        unless row.size == spec.arity do throw (IO.userError "invalid demand row")
        if spec.key > 0 && row[spec.key - 1]? != some (.str key) then throw (IO.userError "misplaced demand row")
        let tuple ← row.toList.mapM fun v => do
          match v with
          | .str s => pure (Val.str s)
          | _ => pure (Val.nat (← IO.ofExcept v.getNat?))
        rows := rows.push tuple
      base := base.insert spec.name rows
  let active ← checkState dir c
  IO.eprintln s!"preview only / {c.producer} / {c.snapshot} / {tickets.size} demand blocks / active={active} / scopes={scopes}"
  return base.toList
end NoemaShell.Demand
