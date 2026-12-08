import NoemaShell.FactStore
import Noema.Layer1.Query
/-!
# `noema-query`: queries across languages, answered from the store only (WG-6596)

```
noema-query --db DB callers NAME [--depth N]   who calls NAME, across languages and over HTTP routes and C ABI symbols
noema-query --db DB users NAME                 every reader, writer and definer of a SQL table (T) or column (T.C)
noema-query --db DB readers KEY                every reader of a settings key
noema-query --db DB effects NAME               what NAME does, itself and through everything it calls
noema-query --db DB unknowns                   every relation no link step could resolve, with its reason
noema-query --db DB stats                      the constructs and facts a query reads
noema-query --db DB check                      relations that name a construct the store does not have
noema-query --db DB commit-facts --repo R FILE...   commit fact files (`Noema.Query.Facts`): sites are checked against layer 1
```

A name is a construct name `<dialect>:<key>`, a key, or the end of a key after a separator (`list_tools`).  Every answer
ends with its `unresolved` section.  The database is opened read-only by every command except `commit-facts`.
-/
open Noema Noema.Json Noema.Api NoemaShell NoemaShell.FactStore Noema.Query Noema.Layer1

structure Cfg where
  db : String := ""
  repo : String := ""
  depth : Nat := 1
  rest : List String := []

def parseArgs : List String → Cfg → Cfg
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--repo" :: v :: r, c => parseArgs r { c with repo := v }
  | "--depth" :: v :: r, c => parseArgs r { c with depth := v.toNat?.getD c.depth }
  | x :: r, c => parseArgs r { c with rest := c.rest ++ [x] }
  | [], c => c

def valueOf? (snap : Snapshot) (id : ObjId) : Option DataVal :=
  match snap.get? id with
  | some (.value vd) => some vd.val
  | _ => none

/-- The exact bytes a layer-1 file holds in the store: its printed tree, or its raw bytes. -/
def fileBytes (snap : Snapshot) (repo path : String) : Option ByteArray :=
  match valueOf? snap (fileId repo path) with
  | some d => (printFile (valueOf? snap) d).toOption
  | none => (valueOf? snap (rawId repo path)).bind bytesOfObject?

def commitFacts (c : Cfg) : IO UInt32 := do
  if c.repo.isEmpty || c.rest.isEmpty then do IO.eprintln "usage: commit-facts --repo R FILE..."; return 2
  let (db, sv) ← openServer c.db
  let hooks := dbHooks db
  let some snap := head? sv | do IO.eprintln "no head revision"; return 1
  let ix := (Index.ofEntries snap.entries).widened fun p =>
    (valueOf? snap (fileId c.repo p)).bind dataToTree
  let mut facts : Array Fact := #[]
  let mut bad : Array String := #[]
  for f in c.rest.drop 1 do
    match parseFile (← IO.FS.readFile f) with
    | .error e => bad := bad.push s!"{f}: {e}"
    | .ok raws =>
      for r in raws do
        match resolve ix (fileId c.repo) (fileBytes snap c.repo) r with
        | .ok fact => facts := facts.push fact
        | .error e => bad := bad.push s!"{f}: {e}"
  for b in bad do IO.eprintln s!"REFUSED {b}"
  let objs := Layer2.typeObjects ++ Query.typeObjects ++ facts.toList.map Fact.object
  match ← commitObjects hooks sv objs s!"WG-6596: {facts.size} cross-language facts" with
  | .error e => do IO.eprintln e; Sqlite.close db; return 1
  | .ok _ => pure ()
  IO.println s!"committed {facts.size} facts, refused {bad.size}"
  Sqlite.close db
  return if bad.isEmpty then 0 else 1

def main (args : List String) : IO UInt32 := do
  let c := parseArgs args {}
  match c.rest with
  | "commit-facts" :: _ => commitFacts c
  | cmd :: more =>
    if c.db.isEmpty then do IO.eprintln "--db DB is required"; return 2
    let ix ← loadIndex c.db
    let arg := more.headD ""
    let out : Option (List String) :=
      match cmd with
      | "callers" => if arg.isEmpty then none else some (callers ix arg c.depth)
      | "users" => if arg.isEmpty then none else some (users ix arg)
      | "readers" => if arg.isEmpty then none else some (readers ix arg)
      | "effects" => if arg.isEmpty then none else some (effects ix arg)
      | "unknowns" => some (unknowns ix)
      | "stats" => some (stats ix)
      | "check" => some (match check ix with | [] => ["check: ok"] | ps => s!"check: {ps.length} problems" :: ps)
      | _ => none
    match out with
    | some ls => do for l in ls do IO.println l
                    return (if cmd == "check" && ls.length > 1 then 1 else 0)
    | none => do IO.eprintln "usage: noema-query --db DB (callers|users|readers|effects) NAME | unknowns | stats | check | commit-facts --repo R FILE..."; return 2
  | [] => do IO.eprintln "usage: noema-query --db DB (callers|users|readers|effects) NAME | unknowns | stats | check | commit-facts --repo R FILE..."; return 2
