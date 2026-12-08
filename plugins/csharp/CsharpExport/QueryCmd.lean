import CsharpExport.Query
import CsharpExport.Routes
import NoemaShell.FactStore
/-!
# `noema-csharp l2` and `noema-csharp facts` (WG-6596)

    noema-csharp l2 EXPORT --db DB --repo NAME --prefix DIR    commit the constructs and their l2.link objects
    noema-csharp facts EXPORT --prefix DIR                    print the facts, for `noema-query commit-facts`

`DIR` is where the exported projects lie in the ingested repository (`dotnet`).
-/
namespace CsharpExport.QueryCmd
open Noema Noema.Json Noema.Api NoemaShell NoemaShell.FactStore Noema.Layer1

def flagOf (args : List String) (name : String) : Option String :=
  match args.dropWhile (· != name) with
  | _ :: v :: _ => some v
  | _ => none

def load (path : String) : IO (List CsharpExport.Rec) := do
  match CsharpExport.decodeFile (← IO.FS.readFile path) with
  | .ok r => pure r
  | .error e => throw (IO.userError e)

def facts (path prefix_ : String) : IO UInt32 := do
  let recs ← load path
  for l in CsharpExport.Query.facts recs prefix_ do IO.println l
  return 0

def l2 (path db repo prefix_ : String) : IO UInt32 := do
  let recs ← load path
  let (dbh, sv) ← openServer db
  let some snap := head? sv | do IO.eprintln "no head revision"; return 1
  let fetch (id : ObjId) : Option DataVal := match snap.get? id with | some (.value vd) => some vd.val | _ => none
  let objs := Noema.Query.Spec.objects fetch (Noema.Layer1.fileId repo) (CsharpExport.Query.specs recs prefix_)
  let all := Noema.Layer2.typeObjects ++ CsharpExport.Query.typeObjects ++ objs
  match ← commitObjects (dbHooks dbh) sv all "WG-6596: C# constructs and links" with
  | .error e => do IO.eprintln e; Sqlite.close dbh; return 1
  | .ok _ => pure ()
  IO.println s!"committed {objs.length / 2} constructs"
  Sqlite.close dbh
  return 0

end CsharpExport.QueryCmd

namespace CsharpExport.QueryCmd
open Noema Noema.Json Noema.Api NoemaShell NoemaShell.FactStore Noema.Layer1

/-- `noema-csharp route-facts --db DB --repo NAME`: the minimal-API routes of the stored C# files, as facts. -/
def routeFacts (db repo : String) : IO UInt32 := do
  let (dbh, sv) ← openServer db
  let some snap := head? sv | do IO.eprintln "no head revision"; return 1
  let ix := Noema.Query.Index.ofEntries snap.entries
  let members : Array String := (ix.constructs.filter fun c => c.dialect == "csharp-roslyn" && c.kind != "type").map (·.name)
  let kinds : Array String := match snap.get? (kindsId "csharp") with
    | some (.value vd) => ((namesOf (vd.val.size + 1) vd.val []).getD []).toArray
    | _ => #[]
  let pre := "syn.file:" ++ repo ++ ":"
  for (id, o) in snap.entries do
    if id.startsWith pre && id.endsWith ".cs" then
      match o with
      | .value vd =>
        match dataToTree vd.val with
        | some t => for l in CsharpExport.Routes.facts members (CsharpExport.Routes.File.ofTree kinds (id.drop pre.length).toString t) do IO.println l
        | none => pure ()
      | _ => pure ()
  Sqlite.close dbh
  return 0

end CsharpExport.QueryCmd
