import CsharpExport.Translate
/-!
# The effects report (WG-6696)

Reflection and native-code (P/Invoke) sites of a C# export, each stated as an effect with

* its location (file, line, column) and the member that holds it;
* its feeding link: where the value that chooses the target comes from, found in the member's operation tree by
  following locals to their definitions (a literal, a parameter, a field, the result of another call, which is itself
  followed) -- the target of a reflective or native call is chosen by data, and this says by which;
* its assumption: what the call relies on that nothing in the program states, so that the host's answer (never an
  approximation) is the only thing the model can use.

An external method (`DllImport`, `LibraryImport`) has no body: its feeding link is the call sites in the export.
-/
namespace CsharpExport.Effects
open CsharpExport CsharpExport.Translate

/-- The definitions of the locals of a tree: a declaration with an initializer, and an assignment to a local. -/
def defsOf (root : Node) : List (String × Node) :=
  (nodesOf 4000 root).flatMap fun m =>
    if m.kind == "VariableDeclarator" then
      match m.kids with
      | [i] => [(m.extra, if i.kind == "VariableInitializer" then (i.kids.headD i) else i)]
      | _ => []
    else if m.kind == "SimpleAssignment" then
      match m.kids with
      | [t, v] => if t.kind == "LocalReference" then [(t.extra, v)] else []
      | _ => []
    else []

/-- Where the value of an expression comes from: its leaves, following locals to their definitions. -/
def sources (defs : List (String × Node)) : Nat → Node → List String
  | 0, _ => ["(deeper)"]
  | f + 1, n =>
    match n.kind with
    | "Literal" => [s!"literal {n.extra}"]
    | "ParameterReference" => [s!"parameter {n.extra}"]
    | "LocalReference" =>
      match defs.filter (·.1 == n.extra) with
      | [] => [s!"local {n.extra} (declared by a loop, pattern or out: no assignment in the body)"]
      | ds => ds.flatMap fun d => (sources defs f d.2).map fun s => s!"{n.extra} <- {s}"
    | "FieldReference" => [s!"field {n.extra}"]
    | "TypeOf" => [s!"typeof {n.extra}"]
    | "Invocation" | "ObjectCreation" | "PropertyReference" =>
      let inner := n.kids.flatMap (sources defs f)
      [s!"{n.extra}(" ++ ", ".intercalate inner ++ ")"]
    | _ => if n.kids.isEmpty then [s!"{n.kind}"] else n.kids.flatMap (sources defs f)

/-- The call-like node of a tree that starts at a position. -/
def siteAt (root : Node) (sl sc : Nat) : Option Node :=
  (nodesOf 4000 root).find? fun m =>
    (m.kind == "Invocation" || m.kind == "PropertyReference" || m.kind == "ObjectCreation")
      && m.span.1 == sl && m.span.2.1 == sc

/-- What a reflective or native call relies on (the host states its answer; nothing here is checked against it). -/
def assumption (kind detail : String) : String :=
  if kind == "pinvoke" then
    if detail.contains '|' || detail == "extern" then
      "the native library named in the declaration is present and exports the entry point with the declared signature; its answers are the host's, a success is not checked against the runtime"
    else
      "the native library or function the call loads or marshals is chosen at run time; the host states the outcome (a missing library is the only outcome checked against the runtime)"
  else if detail == "M:System.Type.GetType(System.String)" then
    "the name resolves to a type in an assembly loaded when the call runs; the host states which type, or null"
  else if detail == "M:System.Activator.CreateInstance(System.Type)" then
    "the type has a public parameterless constructor, which runs; the host states the instance"
  else if detail.startsWith "M:System.Runtime.Loader." || detail.startsWith "M:System.Reflection.Assembly" then
    "the assembly at the path loads into the process; the host states the loaded assembly"
  else if detail.startsWith "M:System.Reflection.CustomAttributeExtensions" then
    "the attribute is present on the member as the loaded assembly declares it; the host states it"
  else
    "the reflected member exists on the type the value names; the host states its answer"

/-- The report lines of every reflection and P/Invoke effect of an export. -/
def report (recs : List Rec) : List String :=
  let owners := (recs.filter (·.tag == "body")).map fun r => unhex (r.toks.getD 0 "")
  let ownerSet := owners.eraseDups
  let trees : List (String × Node) := ownerSet.filterMap fun o =>
    match treeOf recs o with
    | .ok t => some (o, t)
    | .error _ => none
  recs.flatMap fun r =>
    if r.tag == "effect" && (r.toks.getD 1 "" == "reflection" || r.toks.getD 1 "" == "pinvoke") then
      let owner := unhex (r.toks.getD 0 "")
      let kind := r.toks.getD 1 ""
      let detail := unhex (r.toks.getD 2 "")
      let file := unhex (r.toks.getD 3 "")
      let (sl, sc, _, _) := spanAt r 4
      let feeds : List String :=
        match trees.lookup owner with
        | some t =>
          match siteAt t sl sc with
          | some site =>
            let defs := defsOf t
            let args := site.kids.flatMap (sources defs 9)
            if args.isEmpty then ["no argument: the target is fixed by the call itself"] else args
          | none => ["the site is not a call of the body (a read of the member)"]
        | none =>
          -- an external method has no body: its feeding link is its call sites
          let sites := trees.flatMap fun (o, t) =>
            (nodesOf 4000 t).filterMap fun m =>
              if m.kind == "Invocation" && m.extra == owner then
                some (s!"called in {o} at {m.file}:{m.span.1}:{m.span.2.1} with " ++ ", ".intercalate (m.kids.flatMap (sources (defsOf t) 9)))
              else none
          if sites.isEmpty then ["external method with no call site in the export"] else sites
      [s!"effect {kind} in {owner} at {file}:{sl}:{sc} ({detail})"]
        ++ feeds.map (fun f => s!"  feeds: {f}")
        ++ [s!"  assumption: {assumption kind detail}"]
    else []

end CsharpExport.Effects
