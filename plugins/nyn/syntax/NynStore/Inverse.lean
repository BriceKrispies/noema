import NynStore.Field
import NynStore.Literal
import NynStore.Layer2
import NynPlugin.Nmir3Load
import NynSyntax.Census
/-!
# Checked Nyn inverse translation (WG-7146)

An edit constrains a stored kernel definition or its result. The
preimages we search are compiler-authored literal instructions with an exact
token origin. Each candidate is lifted in the original module environment and
checked against the edited definition or executed to compare every result byte.
Only a unique preimage is usable. A source origin is shared by all its inlined occurrences.
-/
namespace NynStore.Inverse
open Noema NynSyntax NynPlugin Literal

abbrev Result := Except String
abbrev Edits := Array (ObjId × SemObject)

structure Request where
  repo : String
  program : String
  item : String
  path : String
  value : String
  /-- When supplied, path names the scalar type of a kernel literal. -/
  oldLiteral : Option String := none

inductive Goal where
  | result (q : Field.Projection) (expected : ByteArray)
  | definition (desired : DefDecl)

structure Change where
  origin : Site
  id : DefId
  goal : Goal
  desired : DefDecl

structure Plan where
  changes : Edits
  source : String
  site : Site
  affected : Array String
  modules : Array (String × ByteArray)

def sourceBytes (values : Field.Values) (repo path : String) : Result ByteArray := do
  let some (_,parts) := values.get? (fileId repo path) >>= fileParts? | throw s!"inverse.file: {path}"
  let mut bytes := ByteArray.empty
  for part in parts do
    match part with
    | .inl gap => bytes := bytes ++ gap
    | .inr key =>
      let some b := values.get? key >>= itemBytes? | throw s!"inverse.item: {key}"
      bytes := bytes ++ b
  return bytes

/-- Retain the actual stored keys, including overload suffixes assigned in other
files. Re-lex and re-parse the entire changed file before replacing any item. -/
def sourceEdit (values : Field.Values) (repo : String) (site : Site) : Result (String × Edits) := do
  let id := fileId repo site.path
  let some d := values.get? id | throw s!"inverse.file: {id}"
  let some fi := Layer1.fileInfo? d | throw "inverse.skeleton"
  let some (_,parts) := fileParts? d | throw "inverse.parts"
  let b ← sourceBytes values repo site.path
  unless fi.head.source == Layer1.sourceIdOfBytes repo "100644" site.path b do
    throw "inverse.stale: source digest"
  let out ← splice b site.offset site
  let keys := parts.filterMap fun p => match p with | .inr k => some k | _ => none
  let parsed := NynSyntax.parse out
  let before := NynSyntax.parse b
  unless parsed.items.size == keys.size && before.items.size == keys.size && parsed.print.data == out.data do
    throw "inverse.shape: item boundaries changed"
  let mut changes : Edits := #[]
  for ((key,it),prev) in (keys.zip parsed.items).zip before.items do
    unless it.kind == prev.kind && it.name == prev.name && it.gap.data == prev.gap.data do
      throw s!"inverse.shape: {key}"
    unless it.core.data == prev.core.data do
      let some old := values.get? key >>= itemBytes? | throw "inverse.item"
      unless old.data == (prev.attached ++ prev.core ++ prev.trailing).data do throw "inverse.stale: item"
      changes := changes.push (key, .value ⟨.adt Layer1.tItem [],itemD it⟩)
  let [(key,_)] := changes.toList | throw "inverse.shape: expected one changed item"
  let sid := Layer1.sourceIdOfBytes repo "100644" site.path out
  let file := Layer1.fileD {fi.head with source := sid, length := out.size} fi.root
  changes := changes.push (sid, Layer1.sourceObject repo "100644" site.path out)
  changes := changes.push (id, .value ⟨.adt Layer1.tFile [], file⟩)
  let updated := changes.foldl (fun vs (k,o) => match o with
    | .value v => vs.insert k v.val
    | _ => vs) values
  unless (← sourceBytes updated repo site.path).data == out.data do throw "inverse.print"
  return (key, changes)

/-- Resolve compiler-local file ids separately in each program. -/
def localPath (root path : String) : String :=
  resolveDir root (path.replace "\\" "/")

def programRoot (values : Field.Values) (repo name : String) : Result String := do
  let pre := fileId repo ""
  let suffix := "/" ++ name ++ "/build.nyn"
  let roots := values.fold (fun acc id _ =>
    if id.startsWith pre && (id.endsWith suffix || id == pre ++ name ++ "/build.nyn") then
      ((id.drop pre.length).dropEnd "/build.nyn".length).toString :: acc
    else acc) []
  let [root] := roots | throw s!"inverse.program: no unique build directory for {name}"
  return root

def header (values : Field.Values) (name : String) : Result NmirObj.Header := do
  let some h := values.get? (NmirObj.moduleId name) >>= NmirObj.Header.ofD
    | throw s!"inverse.header: {name}"
  return h

def readModule (values : Field.Values) (h : NmirObj.Header) : Result NMIR.Module :=
  NmirObj.rebuild h (fun k => values.get? (NmirObj.fnPrefix ++ k))

private def isLiteral (m : NMIR.Module) (f : NMIR.Function) (v : Scalar) (i : NMIR.Inst) : Bool := Id.run do
  let some dest := i.dest | return false
  let some ri := f.registers[dest]? | return false
  let some repr := m.reprs[ri]? | return false
  let cls := (m.vocabulary.find? (·.1 == "value_class")).bind fun t => t.2[repr.klass]?
  return if v.isFloat then i.op == 1 && cls == some "Float" && repr.bits == 8 * v.size
    else i.op == 0 && cls == some "Integer" && (repr.bits == 8 * v.size || (v.ty == "bool" && repr.bits == 1))

def matchesOrigin (site : Site) (file : Nat) (i : NMIR.Inst) : Bool :=
  i.span.file == file && i.span.line == site.line && i.span.column == site.col &&
  i.op == (if site.original.isFloat then 1 else 0) && i.immediate == site.original.bits

/-- Source coordinates after a width change. Other positions are unchanged.
Trap data is not guessed: the compiler comparison rejects any unmodelled change. -/
def moveSpan (site : Site) (file : Nat) (sp : NMIR.Span) : NMIR.Span :=
  if sp.file == file && sp.line == site.line && sp.column > site.col then
    { sp with column := sp.column + site.replacement.spelling.length - site.original.spelling.length }
  else sp

def rewriteFn (site : Site) (file : Nat) (f : NMIR.Function) : NMIR.Function := Id.run do
  let move := moveSpan site file
  let instructions := f.instructions.map fun i =>
    { i with span := move i.span, immediate := if matchesOrigin site file i then site.replacement.bits else i.immediate }
  if site.original.spelling.length == site.replacement.spelling.length then return {f with instructions}
  let dbg := f.debug
  return { f with instructions
                  blocks := f.blocks.map fun b => { b with span := move b.span }
                  terminators := f.terminators.map fun t => { t with span := move t.span }
                  debug := { dbg with span := move dbg.span
                                      sites := dbg.sites.map fun s => { s with call := move s.call }
                                      variables := dbg.variables.map fun v => { v with span := move v.span } } }

private def liftOne (env : Nmir3.Env) (nv : NV.Module) (k : Nat) (f : NMIR.Function) : Result DefDecl := do
  let some adapted := Adapt.fnOf nv nv.reprs.toArray k (Nmir3.toNVFunction f) | throw "inverse.adapt"
  let decls := lowerFn adapted
  let [fn] := decls.filterMap (fun d => match d with | .func fn => some fn | _ => none)
    | throw "inverse.lower"
  Nmir3.translateFunc env decls fn

private def onlyFile (h : NmirObj.Header) (root path : String) : Result (Option Nat) := do
  match h.files.toList.filter (fun (_,p) => localPath root p == path) with
  | [] => return none
  | [(file,_)] => return some file
  | _ => throw s!"inverse.ambiguous: repeated source path {path}"

mutual
/-- Nmir3 represents scalar constants as the bits of a kernel u64. Request a
structural change in the actual definition, including under binders. Multiple
uses must all arise from one source token, or no inverse will match. -/
def replaceWord (old new : UInt64) : Noema.Expr → Noema.Expr
  | .lit (.u64 n) => .lit (.u64 (if n == old then new else n))
  | .fn a e c b => .fn a e c (replaceWord old new b)
  | .app f a => .app (replaceWord old new f) (replaceWord old new a)
  | .letE v b => .letE (replaceWord old new v) (replaceWord old new b)
  | .con t ts k xs => .con t ts k (replaceWords old new xs)
  | .case x alts => .case (replaceWord old new x) (replaceWords old new alts)
  | .prim op xs => .prim op (replaceWords old new xs)
  | .ite x y z => .ite (replaceWord old new x) (replaceWord old new y) (replaceWord old new z)
  | .perform op x => .perform op (replaceWord old new x)
  | e => e
def replaceWords (old new : UInt64) : List Noema.Expr → List Noema.Expr
  | [] => []
  | x :: xs => replaceWord old new x :: replaceWords old new xs
end

def target (values : Field.Values) (p : Program) (r : Request) (id : DefId) :
    Result (Nat × Scalar × Goal) := do
  if let some prev := r.oldLiteral then
    let old ← Literal.parse r.path prev
    let v ← Literal.parse r.path r.value
    let some d := p.def? id | throw s!"inverse.missing_definition: {id}"
    let body := replaceWord old.bits.toUInt64 v.bits.toUInt64 d.body
    if body == d.body then throw "inverse.no_change: literal absent or identical"
    let desired := { d with body }
    Nmir3.checkDef p desired
    return (old.bits,v,.definition desired)
  let q ← Field.resolve values r.repo r.program r.item r.path
  let .prim ty size := q.member | throw "inverse.type: select a scalar leaf"
  let v ← Literal.parse ty r.value
  let (before,_) ← Field.evaluate p q
  return (Layout.le before q.offset size, v, .result q (writeBits before q.offset v))

def Goal.matches (g : Goal) (p : Program) (d : DefDecl) : Bool :=
  match g with
  | .definition wanted => d == wanted
  | .result q expected =>
    match Field.evaluate p q with
    | .ok (got,_) => got.data == expected.data
    | .error _ => false

/-- A literal in multiple kernel bodies is ambiguous even when one of them
is the top-level declaration. -/
def uniqueBody (bodies : Array Nat) : Result Nat := do
  match bodies.toList with
  | [k] => return k
  | [] => throw "inverse.no_change: literal absent"
  | _ => throw s!"inverse.ambiguous: literal in {bodies.size} bodies"

/-- Reject stale evidence in either direction, including a stored link that
would otherwise conceal a second matching body. -/
def ownsClosure (owner : String) (actual : Layer2.Link) (stored : Option Layer2.Link) : Result Bool := do
  let belongs := fun (l : Layer2.Link) => match l.down with
    | [.node item 3 ..] => item == owner
    | _ => false
  if !belongs actual && !stored.any belongs then return false
  unless stored == some actual do throw "inverse.stale: closure source link"
  return true

/-- A source declaration can own several anonymous functions. Recompute
containment from the file skeleton and require the stored link to agree.
Never select by a compiler-assigned closure number. -/
private def literalBody (values : Field.Values) (r : Request) (m : NMIR.Module)
    (parent file : Nat) (path mod prev : String) : Result Nat := do
  let old ← Literal.parse r.path prev
  let some (_,parts) := values.get? (fileId r.repo path) >>= fileParts? | throw "inverse.parts"
  let positions := filePositions (itemId r.repo "") parts values.get?
  let mut bodies := #[]
  for (f,k) in m.functions.zipIdx do
    if k != parent && !f.symbol.startsWith s!"nyn.{mod}.literal." then continue
    unless f.instructions.any (fun i =>
      i.span.file == file && i.immediate == old.bits && isLiteral m f old i) do continue
    if k != parent then
      let actual := L2.linkOf r.repo r.program f (resolveDir "")
        (fun src => if src == path then some positions else none)
      let stored := values.get? (Layer2.linkId "nmir" actual.key) >>= Layer2.Link.ofD
      unless ← ownsClosure (itemId r.repo r.item) actual stored do continue
    bodies := bodies.push k
  uniqueBody bodies

/-- Select a unique preimage by exact kernel definition or full return value. -/
def locate (values : Field.Values) (p : Program) (r : Request) : Result Change := do
  let [mod,fnName] := r.item.splitOn "#" | throw "expected module#function"
  let sym := s!"nyn.{mod}.{fnName}"
  let h ← header values r.program
  let root ← programRoot values r.repo r.program
  let m ← readModule values h
  let some k := m.functions.findIdx? (·.symbol == sym) | throw "inverse.function"
  let some f := m.functions[k]? | throw "inverse.function"
  let key := NmirObj.fnKey r.program sym
  let some link := values.get? (Layer2.linkId "nmir" key) >>= Layer2.Link.ofD | throw "inverse.link"
  let [.node item how ..] := link.down | throw "inverse.unlinked"
  unless item == itemId r.repo r.item && how == 1 do throw "inverse.stale: no exact source link"
  let some (path,_,_) := L2.splitSpan f.span | throw "inverse.span"
  let path := resolveDir "" path
  let some file ← onlyFile h root path | throw s!"inverse.file: {path}"
  let k ← match r.oldLiteral with
    | some prev => literalBody values r m k file path mod prev
    | none => pure k
  let some f := m.functions[k]? | throw "inverse.function"
  let id := Nmir3.fnDefId r.program f.symbol
  let (old,v,goal) ← target values p r id
  if v.bits == old then throw "inverse.no_change"
  let source ← sourceBytes values r.repo path
  let (_,env) := Nmir3.translateWithEnv r.program (m.functions.map (·.symbol)) (Nmir3.adaptEach m)
  let nv := Nmir3.toNV {m with functions := #[]}
  unless p.def? id == some (← liftOne env nv k f) do throw "inverse.stale: layer 3"
  let mut seen : Std.HashSet (Nat × Nat) := {}
  let mut hits := #[]
  for i in f.instructions do
    let pos := (i.span.line, i.span.column)
    if i.span.file == file && i.immediate == old && isLiteral m f v i && !seen.contains pos then
      seen := seen.insert pos
      if let .ok site := atToken path source pos.1 pos.2 old v then
        let d ← liftOne env nv k (rewriteFn site file f)
        let trial := { p with def? := fun k => if k == id then some d else p.def? k }
        Nmir3.checkDef trial d
        if goal.matches trial d then hits := hits.push (site,d)
  let [(site,desired)] := hits.toList | throw s!"inverse.preimage: {hits.size} matching origins for {r.path}"
  return ⟨site,id,goal,desired⟩

private def checkLinks (values : Field.Values) (p : Program) (name : String) (f : NMIR.Function) : Result Unit := do
  let id := Nmir3.fnDefId name f.symbol
  let key := NmirObj.fnKey name f.symbol
  let some up := values.get? (Layer2.upId "nmir" key) >>= Layer2.Translation.ofD
    | throw s!"inverse.missing_translation: {id}"
  unless up.ups == [.defined id "nmir.lower"] do throw s!"inverse.translation: {id}"
  let fetch := fun k => if (p.def? k).isSome then some (.lit (.str k)) else values.get? k
  let problems := Layer2.conformsOne NmirObj.dialect fetch (NmirObj.fnId name f.symbol) f.toD
  unless problems.isEmpty do throw s!"inverse.contract: {problems}"

/-- Re-lift the entire affected program. Preserve the external image, summaries,
links and every definition without an instruction at this origin. -/
private def propagate (values : Field.Values) (p : Program) (name : String)
    (m : NMIR.Module) (file : Nat) (edit : Change) :
    Result (Edits × Array String × ByteArray) := do
  let mut changes : Edits := #[]
  let mut affected := #[]
  let mut fs := #[]
  let mut touched : Std.HashSet String := {}
  let site := edit.origin
  for f in m.functions do
    let next := rewriteFn site file f
    let uses := f.instructions.filter (matchesOrigin site file)
    if !uses.isEmpty then
      unless uses.all (isLiteral m f site.replacement) do throw s!"inverse.width: {f.symbol}"
      touched := touched.insert f.symbol
    -- A different token length also moves debug positions in neighbouring code.
    if !uses.isEmpty || (site.original.spelling.length != site.replacement.spelling.length &&
        f.toD != next.toD) then
      changes := changes.push (NmirObj.fnId name f.symbol, .value ⟨.adt (NmirObj.N "Function") [],next.toD⟩)
    fs := fs.push next
  let next := {m with functions := fs}
  let prog := Nmir3.program name next
  unless prog.fns.size == m.functions.size do throw "inverse.incomplete_program"
  let sums := Nmir3.summaries next
  unless values.get? (L3.imageId name) == some (L3.imageD prog) do throw s!"inverse.image: {name}"
  let (_,env) := Nmir3.translateWithEnv name (m.functions.map (·.symbol)) (Nmir3.adaptEach m)
  let nv := Nmir3.toNV {m with functions := #[]}
  for ((sym,result),i) in prog.fns.zipIdx do
    let id := Nmir3.fnDefId name sym
    let d ← result
    let some old := p.def? id | throw s!"inverse.missing_definition: {id}"
    let some f := m.functions[i]? | throw "inverse.index"
    checkLinks values p name f
    let fx := L3.fxD ((sums.get? sym).getD {})
    unless values.get? (L3.fxId name sym) == some fx do throw s!"inverse.effects: {id}"
    if touched.contains sym then
      unless (← liftOne env nv i f) == old do throw s!"inverse.stale: {id}"
      Nmir3.checkDef p d
      if d == old then throw s!"inverse.erased: {id}"
      if id == edit.id && d != edit.desired then throw s!"inverse.relift: {id}"
      changes := changes.push (id, .defn d)
      affected := affected.push id
    else if d != old then throw s!"inverse.unrelated: {id}"
  return (changes, affected, NMIR.encode next)

def plan (values : Field.Values) (p : Program) (r : Request) : Result Plan := do
  let edit ← locate values p r
  let site := edit.origin
  let (source,sourceOps) ← sourceEdit values r.repo site
  unless source == itemId r.repo r.item do throw s!"inverse.shared_origin: {source}"
  let mut changes := sourceOps
  let mut affected := #[]
  let mut modules := #[]
  let pre := NmirObj.moduleId ""
  let names := values.fold (fun acc id _ =>
    if id.startsWith pre then acc.push (id.drop pre.length).toString else acc) (#[] : Array String)
  for name in names.qsort (· < ·) do
    let h ← header values name
    let root ← programRoot values r.repo name
    if let some file ← onlyFile h root site.path then
      let m ← readModule values h
      let (ops,ids,bytes) ← propagate values p name m file edit
      changes := changes ++ ops
      affected := affected ++ ids
      modules := modules.push (root,bytes)
  unless affected.contains edit.id do throw "inverse.no_definition"
  let replacements := changes.foldl (fun (acc : Std.HashMap DefId DefDecl) (id,o) =>
    match o with | .defn d => acc.insert id d | _ => acc) {}
  let proposed := {p with def? := fun k => (replacements.get? k).orElse fun _ => p.def? k}
  let some updated := proposed.def? edit.id | throw "inverse.missing_target"
  unless edit.goal.matches proposed updated do throw "inverse.interference: combined edit failed"
  return ⟨changes, source, site, affected, modules⟩

end NynStore.Inverse
