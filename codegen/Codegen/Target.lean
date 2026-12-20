import Codegen.Code
import Codegen.Text
/-!
# `Codegen.Target`: the contract every code target implements (WG-6497, under WG-6288)

A *target* turns a `Codegen.Module` (the target-neutral program model of `Codegen.Code`) into the text of
one output language and says how that text is built and checked.  This module is the whole contract; it
knows no language.  `docs/design/target-contract.md` is the design note (the Rust, WGSL and SPIR-V
mappings are there).

A target is two parts, kept apart so that the first is plain data (it can be committed to the store,
hashed and printed in a report) and only the second is a function:

* `TargetSpec`, the data: the target's id and version; the **supported-construct table** (what it prints
  natively, what it prints through a named shim, what it refuses and why); the **toolchain** as hash-pinned
  tool objects and the build steps that run them; the flags its printed meaning depends on; the
  **agreement hook** (how its output is compared with the reference machine); the foreign runtime it adds to
  the trusted base; and the representation choices a lowering must read (`shapes`).
* `Target.print`, the **printer**: `Module → Text`.

`Target.emit` is the one entry point.  It first *checks* the module against the table (`check`): every
construct the module uses must be supported, every name must be printable, and the module must be well
formed in the model's own terms.  Any failure is a named `Refusal` with its construct id and place, and
nothing is printed: a target refuses rather than approximates.  Only a module with no refusal is printed.

**Construct ids.**  A construct has a dotted id.  The ids of the code model are produced here (`tyId`,
`binId`, ... and the scans `moduleUses`); the lowerings that read other forms (Noema IR primitives and
host operations) use the namespaces `prim.<name>` and `host.<operation>` in the same table.  A table entry
is a pattern: an id, or a prefix ending in `.*`; the first entry that matches wins; an id no entry matches
is refused as `unlisted`, so a construct added to the model later is refused by every target until that
target's table lists it.  Adding a construct to the model, a target or a lowering therefore changes data
and one scan arm, never this contract.

Written in the ingestible Lean subset like the rest of `Codegen` (structural and mutual recursion, `Nat`,
`String`, `List`, `Option`, structures of data).
-/
namespace Codegen.Target

open Codegen

/-! ## 1. Construct ids of the code model -/

/-- Id of a type's own constructor (integer and float widths are part of the id: a target that has no
128-bit integer refuses `ty.sint.128` by name). -/
def tyId : Ty → String
  | .sint b => String.append "ty.sint." (Nat.repr b)
  | .uint b => String.append "ty.uint." (Nat.repr b)
  | .float b => String.append "ty.float." (Nat.repr b)
  | .ptr => "ty.ptr"
  | .void => "ty.void"
  | .agg _ => "ty.agg"
  | .fn _ _ => "ty.fn"
  | .sum _ => "ty.sum"
  | .array _ => "ty.array"
  | .str => "ty.str"
  | .big => "ty.big"
  | .clo _ _ => "ty.clo"

def binId : BinOp → String
  | .add => "ex.bin.add" | .sub => "ex.bin.sub" | .mul => "ex.bin.mul" | .div => "ex.bin.div"
  | .rem => "ex.bin.rem" | .band => "ex.bin.band" | .bor => "ex.bin.bor" | .bxor => "ex.bin.bxor"
  | .shl => "ex.bin.shl" | .shr => "ex.bin.shr"

def strOpId : StrOp → String
  | .cat => "ex.strOp.cat" | .eq => "ex.strOp.eq" | .lt => "ex.strOp.lt" | .len => "ex.strOp.len"
  | .byteLen => "ex.strOp.byteLen" | .byteAt => "ex.strOp.byteAt" | .boundary => "ex.strOp.boundary"
  | .slice => "ex.strOp.slice" | .ofSint => "ex.strOp.ofSint" | .ofUint => "ex.strOp.ofUint"
  | .quote => "ex.strOp.quote"
  | .validUtf8 => "ex.strOp.validUtf8" | .ofBytes => "ex.strOp.ofBytes" | .hexBytes => "ex.strOp.hexBytes"

def bigOpId : BigOp → String
  | .lit => "ex.bigOp.lit" | .add => "ex.bigOp.add" | .sub => "ex.bigOp.sub" | .mul => "ex.bigOp.mul"
  | .neg => "ex.bigOp.neg" | .ediv => "ex.bigOp.ediv" | .emod => "ex.bigOp.emod" | .lt => "ex.bigOp.lt"
  | .le => "ex.bigOp.le" | .eq => "ex.bigOp.eq" | .ofS => "ex.bigOp.ofS" | .ofU => "ex.bigOp.ofU"
  | .toS => "ex.bigOp.toS" | .dec => "ex.bigOp.dec" | .ofFloat => "ex.bigOp.ofFloat"
  | .toF32 => "ex.bigOp.toF32" | .toF64 => "ex.bigOp.toF64"

def cmpId : CmpOp → String
  | .eq => "ex.cmp.eq" | .ne => "ex.cmp.ne" | .lt => "ex.cmp.lt" | .le => "ex.cmp.le"
  | .gt => "ex.cmp.gt" | .ge => "ex.cmp.ge" | .ord => "ex.cmp.ord" | .uno => "ex.cmp.uno"

/-- Every id a module of the code model can produce (one width per width-keyed family), by hand: the scans
below are exhaustive over the constructors, this list is what the table's completeness is checked against
(`noema-target-test`: a fixture module uses all of them, and a target's table must not leave one `unlisted`). -/
def allModelIds : List String :=
  ["ty.sint.64", "ty.uint.64", "ty.float.64", "ty.ptr", "ty.void", "ty.agg", "ty.fn",
   "ex.var", "ex.int", "ex.floatBits", "ex.bin.add", "ex.bin.sub", "ex.bin.mul", "ex.bin.div", "ex.bin.rem",
   "ex.bin.band", "ex.bin.bor", "ex.bin.bxor", "ex.bin.shl", "ex.bin.shr",
   "ex.cmp.eq", "ex.cmp.ne", "ex.cmp.lt", "ex.cmp.le", "ex.cmp.gt", "ex.cmp.ge", "ex.cmp.ord", "ex.cmp.uno",
   "ex.bnot", "ex.conv", "ex.bitcast", "ex.sat", "ex.sqrt", "ex.load", "ex.offset", "ex.addr", "ex.call",
   "ex.select", "ex.funcRef", "ex.callInd", "ex.mkAgg", "ex.field",
   "ty.sum", "ty.array", "ex.mkSum", "ex.mkArr", "ex.arrLen", "ex.arrGet", "ex.arrSet", "ex.arrPush",
   "ex.arrMake", "ex.arrSlice", "ex.arrConcat", "st.cases",
   "decl.sum",
   "ty.str", "ty.clo", "ex.strLit", "ex.strOp.cat", "ex.strOp.eq", "ex.strOp.lt", "ex.strOp.len", "ex.strOp.byteLen",
   "ex.strOp.byteAt", "ex.strOp.boundary", "ex.strOp.slice", "ex.strOp.ofSint", "ex.strOp.ofUint", "ex.strOp.quote",
   "ex.strOp.validUtf8", "ex.strOp.ofBytes", "ex.strOp.hexBytes",
   "ex.recUpd", "ex.mkClo", "ex.callClo", "st.fail", "ty.big", "ex.bigOp.lit", "ex.bigOp.add", "ex.bigOp.sub",
   "ex.bigOp.mul", "ex.bigOp.neg", "ex.bigOp.ediv", "ex.bigOp.emod", "ex.bigOp.lt", "ex.bigOp.le", "ex.bigOp.eq",
   "ex.bigOp.ofS", "ex.bigOp.ofU", "ex.bigOp.toS", "ex.bigOp.dec", "ex.bigOp.ofFloat", "ex.bigOp.toF32", "ex.bigOp.toF64",
   "st.set", "st.store", "st.eval", "st.copyBytes", "st.zeroBytes", "st.trap", "st.goto", "st.branch",
   "st.switch", "st.ret", "st.retVoid", "st.unreachable", "st.ite", "st.sw", "st.loop", "st.brk", "st.cont",
   "decl.func", "decl.externFunc", "decl.externData", "decl.data", "decl.note", "decl.aggregate"]

/-- The ids of the value constructs (WG-6501): sums and arrays.  A target whose output has no such value
(C: only byte-addressed memory) does not list them, so it refuses them as `unlisted`. -/
def valueIds : List String :=
  ["ty.sum", "ty.array", "ex.mkSum", "ex.mkArr", "ex.arrLen", "ex.arrGet", "ex.arrSet", "ex.arrPush",
   "ex.arrMake", "ex.arrSlice", "ex.arrConcat", "st.cases",
   "decl.sum"]

/-- The ids added for the lowering of kernel definitions (WG-6697): text, closures with captured values, record
update and the structured failure.  C lists none of them, so it refuses them as `unlisted`; the lowering of
`Codegen.Kernel` is what uses them. -/
def kernelIds : List String :=
  ["ty.str", "ty.clo", "ex.strLit", "ex.strOp.cat", "ex.strOp.eq", "ex.strOp.lt", "ex.strOp.len", "ex.strOp.byteLen",
   "ex.strOp.byteAt", "ex.strOp.boundary", "ex.strOp.slice", "ex.strOp.ofSint", "ex.strOp.ofUint", "ex.strOp.quote",
   "ex.strOp.validUtf8", "ex.strOp.ofBytes", "ex.strOp.hexBytes",
   "ex.recUpd", "ex.mkClo", "ex.callClo", "st.fail", "ty.big", "ex.bigOp.lit", "ex.bigOp.add", "ex.bigOp.sub",
   "ex.bigOp.mul", "ex.bigOp.neg", "ex.bigOp.ediv", "ex.bigOp.emod", "ex.bigOp.lt", "ex.bigOp.le", "ex.bigOp.eq",
   "ex.bigOp.ofS", "ex.bigOp.ofU", "ex.bigOp.toS", "ex.bigOp.dec", "ex.bigOp.ofFloat", "ex.bigOp.toF32", "ex.bigOp.toF64"]

/-- A producer's marker for something it refused to lower: an identifier beginning with this text
(the nyn lowering writes `ECG_REFUSED_OPCODE_<n>`).  A module that contains one is refused by every
target, with the marker's name. -/
def refusedMarker : String := "ECG_REFUSED"

/-- Ids that do not belong to a target's table: the model's own well-formedness and the producer's
refusal markers.  They refuse under every target. -/
def modelId (id : String) : Bool := String.isPrefixOf "model." id || String.isPrefixOf "lowering." id

def add (acc : List String) (id : String) : List String :=
  if acc.contains id then acc else id :: acc

mutual
def tyAcc : Ty → List String → List String
  | .fn ps r, acc => tyAcc r (tyListAcc ps (add acc "ty.fn"))
  | .array t, acc => tyAcc t (add acc "ty.array")
  | .clo ps r, acc => tyAcc r (tyListAcc ps (add acc "ty.clo"))
  | t, acc => add acc (tyId t)
def tyListAcc : List Ty → List String → List String
  | [], acc => acc
  | t :: ts, acc => tyListAcc ts (tyAcc t acc)
end

def nameAcc (marker : String → String) (x : String) (plain : String) (acc : List String) : List String :=
  if String.isPrefixOf refusedMarker x then add acc (marker x) else add acc plain

mutual
def exAcc : Ex → List String → List String
  | .var x, acc => nameAcc (fun n => String.append "lowering.refused." n) x "ex.var" acc
  | .int ty _, acc => tyAcc ty (add acc "ex.int")
  | .floatBits b _, acc => add (add acc "ex.floatBits") (tyId (.float b))
  | .bin op ty a b, acc => exAcc b (exAcc a (tyAcc ty (add acc (binId op))))
  | .cmp op ty a b, acc => exAcc b (exAcc a (tyAcc ty (add acc (cmpId op))))
  | .bnot ty a, acc => exAcc a (tyAcc ty (add acc "ex.bnot"))
  | .conv to fr a, acc => exAcc a (tyAcc fr (tyAcc to (add acc "ex.conv")))
  | .bitcast to fr a, acc =>
      exAcc a (tyAcc fr (tyAcc to (add (if Ty.bits to == Ty.bits fr then acc else add acc "model.bitcast.width")
        "ex.bitcast")))
  | .sat to fr a, acc => exAcc a (tyAcc fr (tyAcc to (add acc "ex.sat")))
  | .sqrt ty a, acc => exAcc a (tyAcc ty (add acc "ex.sqrt"))
  | .load ty a, acc => exAcc a (tyAcc ty (add acc "ex.load"))
  | .offset a b, acc => exAcc b (exAcc a (add acc "ex.offset"))
  | .addr _, acc => add acc "ex.addr"
  | .call f args, acc =>
      exListAcc args (nameAcc (fun n => String.append "lowering.refused." n) f "ex.call" acc)
  | .select c a b, acc => exAcc b (exAcc a (exAcc c (add acc "ex.select")))
  | .funcRef _, acc => add acc "ex.funcRef"
  | .callInd t f args, acc =>
      exListAcc args (exAcc f (tyAcc t (add acc (match t with
        | .fn _ _ => "ex.callInd"
        | _ => "model.callInd.signature"))))
  | .mkAgg _ fs, acc => exListAcc fs (add acc "ex.mkAgg")
  | .field e _, acc => exAcc e (add acc "ex.field")
  | .mkSum n _ fs, acc => exListAcc fs (tyAcc (.sum n) (add acc "ex.mkSum"))
  | .mkArr t es, acc => exListAcc es (tyAcc t (add acc "ex.mkArr"))
  | .arrLen a, acc => exAcc a (add acc "ex.arrLen")
  | .arrGet t a i, acc => exAcc i (exAcc a (tyAcc t (add acc "ex.arrGet")))
  | .arrSet t a i v, acc => exAcc v (exAcc i (exAcc a (tyAcc t (add acc "ex.arrSet"))))
  | .arrPush t a v, acc => exAcc v (exAcc a (tyAcc t (add acc "ex.arrPush")))
  | .arrMake t n v, acc => exAcc v (exAcc n (tyAcc t (add acc "ex.arrMake")))
  | .arrSlice t a o n, acc => exAcc n (exAcc o (exAcc a (tyAcc t (add acc "ex.arrSlice"))))
  | .arrConcat t a b, acc => exAcc b (exAcc a (tyAcc t (add acc "ex.arrConcat")))
  | .strLit _, acc => add (add acc "ex.strLit") "ty.str"
  | .strOp op args, acc => exListAcc args (add acc (strOpId op))
  | .bigOp op args, acc => exListAcc args (add (add acc (bigOpId op)) "ty.big")
  | .recUpd _ b fs, acc => fieldsAcc fs (exAcc b (add acc "ex.recUpd"))
  | .mkClo t _ caps, acc => exListAcc caps (tyAcc t (add acc "ex.mkClo"))
  | .callClo t f args, acc => exListAcc args (exAcc f (tyAcc t (add acc (match t with
        | .clo _ _ => "ex.callClo"
        | _ => "model.callClo.signature"))))
def fieldsAcc : List (String × Ex) → List String → List String
  | [], acc => acc
  | f :: fs, acc => fieldsAcc fs (exAcc f.2 acc)
def exListAcc : List Ex → List String → List String
  | [], acc => acc
  | e :: es, acc => exListAcc es (exAcc e acc)
end

mutual
def stAcc : St → List String → List String
  | .set _ e, acc => exAcc e (add acc "st.set")
  | .store ty a v, acc => exAcc v (exAcc a (tyAcc ty (add acc "st.store")))
  | .eval e, acc => exAcc e (add acc "st.eval")
  | .copyBytes d a _, acc => exAcc a (exAcc d (add acc "st.copyBytes"))
  | .zeroBytes d _, acc => exAcc d (add acc "st.zeroBytes")
  | .trap c e, acc => exAcc e (exAcc c (add acc "st.trap"))
  | .goto _, acc => add acc "st.goto"
  | .branch c _ _, acc => exAcc c (add acc "st.branch")
  | .switch ty e _ _, acc => exAcc e (tyAcc ty (add acc "st.switch"))
  | .ret e, acc => exAcc e (add acc "st.ret")
  | .retVoid, acc => add acc "st.retVoid"
  | .unreachable, acc => add acc "st.unreachable"
  | .ite c t e, acc => stListAcc e (stListAcc t (exAcc c (add acc "st.ite")))
  | .sw ty e arms d, acc => stListAcc d (swAcc arms (exAcc e (tyAcc ty (add acc "st.sw"))))
  | .loop _ body, acc => stListAcc body (add acc "st.loop")
  | .brk _, acc => add acc "st.brk"
  | .cont _, acc => add acc "st.cont"
  | .cases n e arms d, acc => stListAcc d (casesAcc arms (exAcc e (tyAcc (.sum n) (add acc "st.cases"))))
  | .fail e, acc => exAcc e (add acc "st.fail")
def casesAcc : List (String × List String × List St) → List String → List String
  | [], acc => acc
  | arm :: rest, acc => casesAcc rest (stListAcc arm.2.2 acc)
def swAcc : List (Nat × List St) → List String → List String
  | [], acc => acc
  | arm :: rest, acc => swAcc rest (stListAcc arm.2 acc)
def stListAcc : List St → List String → List String
  | [], acc => acc
  | x :: xs, acc => stListAcc xs (stAcc x acc)
end

def blockAcc : List Block → List String → List String
  | [], acc => acc
  | .mk _ body :: bs, acc => blockAcc bs (stListAcc body acc)

def varTys : List Var → List Ty
  | [] => []
  | .mk _ t :: vs => t :: varTys vs

/-! ## 2. Names a printer may not use -/

/-- The names a declaration introduces: itself, its parameters, locals, stack objects and block labels,
or an aggregate's fields. -/
def declNames : Decl → List String
  | .func (.mk n _ _ ps ls ss _ bs) =>
      n :: (ps.map (fun (.mk x _) => x) ++ ls.map (fun (.mk x _) => x) ++ ss.map (fun (.mk x _ _) => x) ++
        bs.map (fun (.mk l _) => l))
  | .externFunc n _ _ _ => [n]
  | .externData n _ => [n]
  | .data n _ _ _ _ => [n]
  | .note _ => []
  | .aggregate n fs => n :: fs.map (·.1)
  | .sum n cs => n :: cs.map (·.1)

/-- One place of a module and the distinct construct ids it uses.  A place is `func <name>`,
`extern <name>`, `data <name>`, `aggregate <name>` or `note`. -/
structure Use where
  site : String
  ids : List String
  /-- the names the place introduces (checked against the target's reserved identifiers) -/
  names : List String

def declUse (d : Decl) : Use :=
  match d with
  | .func (.mk n _ r ps ls _ _ bs) =>
      { site := String.append "func " n,
        ids := blockAcc bs (tyListAcc (r :: (varTys ps ++ varTys ls)) ["decl.func"]),
        names := declNames d }
  | .externFunc n _ r ps =>
      { site := String.append "extern " n, ids := tyListAcc (r :: ps) ["decl.externFunc"], names := declNames d }
  | .externData n _ => { site := String.append "extern " n, ids := ["decl.externData"], names := declNames d }
  | .data n _ _ _ _ => { site := String.append "data " n, ids := ["decl.data"], names := declNames d }
  | .note _ => { site := "note", ids := ["decl.note"], names := [] }
  | .aggregate n fs =>
      { site := String.append "aggregate " n, ids := tyListAcc (fs.map (·.2)) ["decl.aggregate"],
        names := declNames d }
  | .sum n cs =>
      { site := String.append "sum " n, ids := tyListAcc (cs.map (·.2)).flatten ["decl.sum"],
        names := declNames d }

def declUses : List Decl → List Use
  | [] => []
  | d :: ds => declUse d :: declUses ds

/-- Every place of a code-model module with the construct ids it uses (each id once per place) and the
names it introduces: the scan of the code model.  A target over another program model supplies its own scan
of the same shape (`Target.uses`). -/
def moduleUses : Module → List Use
  | .mk ds => declUses ds

/-! ## 3. The data of a target -/

/-- How a target treats a construct.  `native`: printed as the target's own construct.  `shim n`: printed
through the named helper of the target's prelude or runtime (the shim is part of what agreement tests).
`refused why`: named refusal with its reason. -/
inductive Support where
  | native : Support
  | shim : String → Support
  | refused : String → Support

/-- Where a tool runs, mirroring `Noema.ToolTier` and the toolchain trees of WG-6575: the host
AppContainer with the binary and its pinned children; a tool object carrying a hash manifest of a whole
tree (`manifestKey` is the SHA-256 of the manifest's canonical text, `docs/SECURITY.md`, "Toolchain
trees"); or a pinned container image. -/
inductive Tier where
  | appContainer : Tier
  | tree : String → Tier
  | container : String → String → Tier

/-- A toolchain component as a hash-pinned tool object: the object's id in the store, its tier, and the
SHA-256 of every file the pin covers (name, hash; the binary first).  Nothing here is trusted until the
shell has hashed the installed files and found them equal (`pinMismatches`). -/
structure ToolPin where
  object : String
  tier : Tier
  files : List (String × String)

/-- One step of building the target's output: a pinned tool run with its flags over an artifact kind
(`source`, `object`, `executable`, `module`, ...) to another. -/
structure Step where
  name : String
  object : String
  flags : List String
  consumes : String
  produces : String

/-- How the target's output is compared with the reference machine (the harness is WG-6498's; this is
what it needs from a target).  `observables` are the compared fields of an observation (`outcome`,
`console`, `exit`), `projections` the named normalisations applied to both sides first, `variants` the
builds or runs of one output (name, extra run arguments), and `memoryBytes`/`wallMs` the limits every run
has.  `corpus` names the shared corpus group the target runs. -/
structure AgreementHook where
  reference : String
  corpus : String
  observables : List String
  projections : List String
  variants : List (String × List String)
  memoryBytes : Nat
  wallMs : Nat

structure TargetSpec where
  id : String
  /-- bumped when the printed meaning of any construct changes -/
  version : Nat
  supports : List (String × Support)
  /-- identifiers the output language reserves: a module that introduces one is refused -/
  reserved : List String
  tools : List ToolPin
  steps : List Step
  /-- flags the printed meaning depends on: every step that builds the output carries them -/
  requiredFlags : List String
  /-- flags that would change the printed meaning: no step carries them -/
  forbiddenFlags : List String
  agreement : AgreementHook
  /-- foreign code the output relies on at run time, listed in the trusted base (docs/SECURITY.md) -/
  trusted : List String
  /-- representation choices a lowering reads: key (`record`, `sum`, `array`, `string`, `ident`) and the
  target's choice -/
  shapes : List (String × String)

/-- A named refusal: the target, the construct id, the place in the module and the reason. -/
structure Refusal where
  target : String
  construct : String
  site : String
  reason : String

def Refusal.name (r : Refusal) : String :=
  String.append "refused:" (String.append r.target (String.append ":" r.construct))

def Refusal.text (r : Refusal) : String :=
  String.append r.name (String.append " at " (String.append r.site (String.append ": " r.reason)))

/-! ## 4. The table -/

def patMatch (pat id : String) : Bool :=
  if String.endsWith pat ".*" then String.isPrefixOf (String.dropEnd pat 1).toString id else pat == id

def lookupSupport : List (String × Support) → String → Option Support
  | [], _ => none
  | (p, s) :: rest, id => if patMatch p id then some s else lookupSupport rest id

/-- What the table says of an id: `none` is `unlisted`. -/
def TargetSpec.support (s : TargetSpec) (id : String) : Option Support := lookupSupport s.supports id

/-- Whether the target prints the construct (natively or through a shim). -/
def TargetSpec.supports? (s : TargetSpec) (id : String) : Bool :=
  match s.support id with
  | some .native => true
  | some (.shim _) => true
  | _ => false

/-- The reason the table gives for refusing an id (`unlisted` when no entry matches), `none` if supported. -/
def TargetSpec.why (s : TargetSpec) (id : String) : Option String :=
  match s.support id with
  | some .native => none
  | some (.shim _) => none
  | some (.refused r) => some r
  | none => some "unlisted: the target's table does not list this construct"

/-- The ids the table refuses by an explicit entry whose pattern starts with `pfx` and has no wildcard
(the host operations a backend declines, for instance). -/
def TargetSpec.refusedIds (s : TargetSpec) (pfx : String) : List String :=
  (s.supports.filter fun (p, v) =>
    String.isPrefixOf pfx p && !String.endsWith p ".*" &&
      (match v with | .refused _ => true | _ => false)).map (·.1)

/-! ## 5. Checking a module -/

def refusalFor (s : TargetSpec) (site id : String) : Option Refusal :=
  if String.isPrefixOf "model." id then
    some { target := s.id, construct := id, site := site,
           reason := "the module is not well formed in the model's own terms" }
  else if String.isPrefixOf "lowering." id then
    some { target := s.id, construct := id, site := site,
           reason := "the producer refused to lower this and marked it in the module" }
  else
    (s.why id).map fun why => { target := s.id, construct := id, site := site, reason := why }

def useRefusals (s : TargetSpec) (u : Use) : List Refusal :=
  (u.ids.map (refusalFor s u.site)).filterMap id

def reservedRefusals (s : TargetSpec) (site : String) : List String → List Refusal
  | [] => []
  | n :: ns =>
      (if s.reserved.contains n then
        [{ target := s.id, construct := "name.reserved", site := site,
           reason := String.append "the identifier is reserved by the output language: " n }]
       else []) ++ reservedRefusals s site ns

/-- Every refusal of the places under the target's table, in order.  Empty exactly when the target can
print the module they were scanned from. -/
def checkUses (s : TargetSpec) : List Use → List Refusal
  | [] => []
  | u :: us => (useRefusals s u ++ reservedRefusals s u.site u.names) ++ checkUses s us

/-- The refusals of a code-model module. -/
def check (s : TargetSpec) (m : Module) : List Refusal := checkUses s (moduleUses m)

/-- The problems of a step's flag list: a required flag missing or a forbidden flag present. -/
def flagProblems (s : TargetSpec) (flags : List String) : List String :=
  (s.requiredFlags.filter (fun f => !flags.contains f)).map (String.append "flag.missing:") ++
  (s.forbiddenFlags.filter (fun f => flags.contains f)).map (String.append "flag.forbidden:")

/-- Every step's flag problems, as `step: problem`. -/
def stepProblems (s : TargetSpec) : List String :=
  (s.steps.map fun st => (flagProblems s st.flags).map (fun p => String.append st.name (String.append ": " p))).flatten

/-- Pin check: the hash the shell computed for each named file of a pin against the pinned one.  Returns
`object/file: expected, found` for every file that differs or is missing from `found`. -/
def pinMismatches (p : ToolPin) (found : List (String × String)) : List String :=
  (p.files.filterMap fun (n, h) =>
    match found.lookup n with
    | some h2 => if h2 == h then none else
        some (String.append p.object (String.append "/" (String.append n (String.append ": expected " (String.append h
          (String.append ", found " h2))))))
    | none => some (String.append p.object (String.append "/" (String.append n ": not found"))))

/-! ## 6. Agreement -/

/-- What one run of an output (or of the reference machine) observed. -/
structure Observation where
  outcome : String
  console : String
  exit : Nat

/-- The observable fields on which two observations differ (only the fields the hook compares). -/
def disagreements (h : AgreementHook) (reference got : Observation) : List String :=
  (if h.observables.contains "outcome" && reference.outcome != got.outcome then ["outcome"] else []) ++
  (if h.observables.contains "console" && reference.console != got.console then ["console"] else []) ++
  (if h.observables.contains "exit" && reference.exit != got.exit then ["exit"] else [])

/-! ## 7. The target and its one entry point -/

/-- A target over the program model `M` (the code model, `Codegen.Module`, for every printer of
`Codegen.Code`; another model for a target that prints from it, such as a SPIR-V module or kernel
definitions): its data, the scan of `M` that lists the constructs and names each place uses, and the printer. -/
structure Target (M : Type) where
  spec : TargetSpec
  uses : M → List Use
  print : M → Text

inductive Emission where
  | ok : Text → Emission
  | refused : List Refusal → Emission

def Target.check {M : Type} (t : Target M) (m : M) : List Refusal := checkUses t.spec (t.uses m)

def Target.emit {M : Type} (t : Target M) (m : M) : Emission :=
  match t.check m with
  | [] => .ok (t.print m)
  | rs => .refused rs

theorem Target.emit_ok {M : Type} {t : Target M} {m : M} {x : Text} (h : t.emit m = .ok x) :
    t.check m = [] ∧ x = t.print m := by
  unfold Target.emit at h
  cases hc : t.check m with
  | nil => rw [hc] at h; exact ⟨rfl, (Emission.ok.inj h).symm⟩
  | cons r rs => rw [hc] at h; cases h

theorem Target.emit_refused {M : Type} {t : Target M} {m : M} {rs : List Refusal}
    (h : t.emit m = .refused rs) : t.check m = rs ∧ rs ≠ [] := by
  unfold Target.emit at h
  cases hc : t.check m with
  | nil => rw [hc] at h; cases h
  | cons r rs' =>
    rw [hc] at h
    have e := Emission.refused.inj h
    subst e
    exact ⟨rfl, by simp⟩

theorem Target.emit_total {M : Type} (t : Target M) (m : M) :
    (∃ x, t.emit m = .ok x) ∨ (∃ rs, t.emit m = .refused rs) := by
  unfold Target.emit
  cases t.check m with
  | nil => exact Or.inl ⟨_, rfl⟩
  | cons r rs => exact Or.inr ⟨_, rfl⟩

/-- The canonical text of everything about the target that can change what it produces: id, version,
the table, the tools with their pinned hashes, the steps with their flags and the agreement hook.  The
build key of an output is the SHA-256 of this text, a separator and the printed text (`buildKeyInput`), so
a changed table, flag, compiler hash or name in the module is a different build. -/
def Support.text : Support → String
  | .native => "native"
  | .shim n => String.append "shim " n
  | .refused r => String.append "refused " r

def Tier.text : Tier → String
  | .appContainer => "app-container"
  | .tree k => String.append "tree " k
  | .container i d => String.append "container " (String.append i (String.append "@" d))

def lines (xs : List String) : String := String.intercalate "\n" xs

def TargetSpec.identity (s : TargetSpec) : String :=
  lines (
    [String.append "target " s.id, String.append "version " (Nat.repr s.version)] ++
    s.supports.map (fun (p, v) => String.append "support " (String.append p (String.append " " v.text))) ++
    s.reserved.map (String.append "reserved ") ++
    s.tools.map (fun p => String.append "tool " (String.append p.object (String.append " " (String.append p.tier.text
      (String.append " " (String.intercalate "," (p.files.map (fun (n, h) => String.append n (String.append "=" h)))))))))
    ++ s.steps.map (fun st => String.append "step " (String.append st.name (String.append " " (String.append st.object
      (String.append " " (String.intercalate " " st.flags)))))) ++
    s.requiredFlags.map (String.append "required ") ++ s.forbiddenFlags.map (String.append "forbidden ") ++
    s.shapes.map (fun (k, v) => String.append "shape " (String.append k (String.append " " v))) ++
    s.trusted.map (String.append "trusted "))

/-- What the build key of `m` under `t` is the hash of (the shell hashes it: this module has no hash). -/
def Target.buildKeyInput {M : Type} (t : Target M) (m : M) : String :=
  String.append t.spec.identity (String.append "\n--\n" (Text.render (t.print m)))

end Codegen.Target
