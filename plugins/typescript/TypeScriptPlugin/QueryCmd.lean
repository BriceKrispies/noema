import TypeScriptPlugin.Query
import NoemaShell.FactStore
/-!
# `noema-ts query-l2` and `noema-ts query-facts` (WG-6596)

    noema-ts query-l2 --db DB --repo NAME       commit the constructs of the stored TypeScript files, with their l2.link
    noema-ts query-facts --db DB --repo NAME    print the facts, for `noema-query commit-facts`

Both read the layer-1 trees of the `typescript` and `tsx` files of the repository from the store.
-/
namespace TypeScriptPlugin.QueryCmd
open Noema Noema.Json Noema.Api NoemaShell NoemaShell.FactStore Noema.Layer1

def flagOf (args : List String) (name : String) : Option String :=
  match args.dropWhile (· != name) with
  | _ :: v :: _ => some v
  | _ => none

/-- The stored files of the repository whose grammar is TypeScript or TSX. -/
def loadFiles (snap : Snapshot) (repo : String) : List TypeScriptPlugin.Query.File := Id.run do
  let pre := "syn.file:" ++ repo ++ ":"
  let mut out : List TypeScriptPlugin.Query.File := []
  let mut kindsOf : Std.HashMap String (Array String) := {}
  for g in ["typescript", "tsx"] do
    match snap.get? (kindsId g) with
    | some (.value vd) =>
      match namesOf (vd.val.size + 1) vd.val [] with
      | some ns => kindsOf := kindsOf.insert g ns.toArray
      | none => pure ()
    | _ => pure ()
  for (id, o) in snap.entries do
    if id.startsWith pre then
      match o with
      | .value vd =>
        match dataToTree vd.val with
        | some t =>
          if t.grammar == "typescript" || t.grammar == "tsx" then
            out := out ++ [TypeScriptPlugin.Query.File.ofTree (kindsOf.getD t.grammar #[]) (id.drop pre.length).toString t]
        | none => pure ()
      | _ => pure ()
  return out

def run (args : List String) (commit : Bool) : IO UInt32 := do
  let some db := flagOf args "--db" | do IO.eprintln "--db DB"; return 2
  let repo := (flagOf args "--repo").getD "quarry"
  let (dbh, sv) ← openServer db
  let some snap := head? sv | do IO.eprintln "no head revision"; return 1
  let files := loadFiles snap repo
  let (specs, lines) := TypeScriptPlugin.Query.analyse files
  if commit then
    let fetch (id : ObjId) : Option DataVal := match snap.get? id with | some (.value vd) => some vd.val | _ => none
    let objs := Noema.Query.Spec.objects fetch (Noema.Layer1.fileId repo) specs
    let all := Noema.Layer2.typeObjects ++ TypeScriptPlugin.Query.typeObjects ++ objs
    match ← commitObjects (dbHooks dbh) sv all "WG-6596: TypeScript constructs and links" with
    | .error e => do IO.eprintln e; Sqlite.close dbh; return 1
    | .ok _ => pure ()
    IO.println s!"committed {specs.length} constructs of {files.length} files"
  else
    for l in lines do IO.println l
  Sqlite.close dbh
  return 0

end TypeScriptPlugin.QueryCmd
