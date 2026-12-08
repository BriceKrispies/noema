import Noema.Graph.Deps
import Noema.Api.Codec
import Noema.Tool.Tree
/-!
# Human-readable projections

Deterministic, revision-specific renderings of a snapshot.  They are derived
views only: nothing here is ever parsed back into the canonical program.

* `Expr.pretty` — textual rendering with generated binder names (`x3` is the
  binder introduced at depth 3; de Bruijn indices determine names, so the
  rendering of alpha-equivalent terms is identical).
* `Snapshot.toMarkdown` — documentation: types, effects, definitions with
  types, dependencies and reachable host authority, machines, propositions.
* `Snapshot.toDot` — dependency graph in Graphviz DOT.
-/
namespace Noema.Project
open Noema.Api

def binderName (depth : Nat) : String := s!"x{depth}"

def nameAt (ctx : List String) (i : Nat) : String := ctx.getD i s!"?{i}"

def primSym : Prim → Option String
  | .intAdd => some "+" | .intSub => some "-" | .intMul => some "*" | .intDiv => some "/"
  | .intMod => some "%" | .intLt => some "<" | .intLe => some "<=" | .intEq => some "=="
  | .boolAnd => some "&&" | .boolOr => some "||" | .strAppend => some "++"
  | _ => none

def joinWith (sep : String) : List String → String
  | [] => ""
  | [s] => s
  | s :: ss => s ++ sep ++ joinWith sep ss

def hexNat (n : Nat) : String := "0x" ++ String.ofList (Nat.toDigits 16 n)

/-- Textual literal: fixed-width integers by their integer meaning with a width
suffix, a `char` by its code point, floats by their IEEE bit pattern, byte buffers as hexadecimal bytes. -/
def litText : Lit → String
  | .int v => toString v | .bool b => toString b | .str s => Json.quote s
  | .unit => "()" | .u64 v => s!"{v}u64"
  | .u8 v => s!"{v}u8" | .u16 v => s!"{v}u16" | .u32 v => s!"{v}u32"
  | .i32 v => s!"{IntWidth.i32.toInt v.toNat}i32" | .i64 v => s!"{IntWidth.i64.toInt v.toNat}i64"
  | .f32 v => s!"f32bits({hexNat v.toNat})" | .f64 v => s!"f64bits({hexNat v.toNat})"
  | .i8 v => s!"{IntWidth.i8.toInt v.toNat}i8" | .i16 v => s!"{IntWidth.i16.toInt v.toNat}i16"
  | .u128 lo hi => s!"{lo.toNat + 2 ^ 64 * hi.toNat}u128"
  | .i128 lo hi => s!"{IntWidth.i128.toInt (lo.toNat + 2 ^ 64 * hi.toNat)}i128"
  | .char c => s!"char({hexNat c.val.toNat})"
  | .bytes v => "bytes[" ++ joinWith " " (v.bytes.map fun b => hexNat b.toNat) ++ "]"

mutual
def pretty (ctx : List String) : Expr → String
  | .var i => nameAt ctx i
  | .lit l => litText l
  | .fn dom eff cod body =>
    let self := s!"f{ctx.length}"
    let x := binderName (ctx.length + 1)
    let effs := if eff.isEmpty then "" else " !" ++ toString eff
    s!"(fn {self}({x} : {dom}) : {cod}{effs} => " ++ pretty (x :: self :: ctx) body ++ ")"
  | .app f a => "(" ++ pretty ctx f ++ " " ++ pretty ctx a ++ ")"
  | .letE v b =>
    let x := binderName ctx.length
    s!"(let {x} = " ++ pretty ctx v ++ " in " ++ pretty (x :: ctx) b ++ ")"
  | .ref d ts => if ts.isEmpty then d else s!"{d}[{Ty.fmtList ts}]"
  | .con t ts k args =>
    let targs := if ts.isEmpty then "" else s!"[{Ty.fmtList ts}]"
    s!"{t}{targs}.{k}(" ++ prettyList ctx args ++ ")"
  | .case s alts => "(case " ++ pretty ctx s ++ " of " ++ prettyAlts ctx 0 alts ++ ")"
  | .prim p args =>
    match primSym p, prettyArgs ctx args with
    | some sym, [a, b] => "(" ++ a ++ s!" {sym} " ++ b ++ ")"
    | _, rs => s!"{p.name}(" ++ joinWith ", " rs ++ ")"
  | .ite c t e => "(if " ++ pretty ctx c ++ " then " ++ pretty ctx t ++ " else " ++ pretty ctx e ++ ")"
  | .perform op a => s!"perform {op}(" ++ pretty ctx a ++ ")"
  | .fail ty m => s!"fail[{ty}] {Json.quote m}"
def prettyList (ctx : List String) : List Expr → String
  | [] => ""
  | e :: es => match es with
    | [] => pretty ctx e
    | _ => pretty ctx e ++ ", " ++ prettyList ctx es
def prettyArgs (ctx : List String) : List Expr → List String
  | [] => []
  | e :: es => pretty ctx e :: prettyArgs ctx es
/-- Alternatives do not record their arity; field binders are shown as
`k(..)` and referenced by de Bruijn-derived names in the body. -/
def prettyAlts (ctx : List String) (k : Nat) : List Expr → String
  | [] => ""
  | a :: as => s!"| {k} => " ++ pretty ctx a ++ " " ++ prettyAlts ctx (k + 1) as
end

/-- Render an alternative body with the constructor's field names bound. -/
def prettyAlt (ctx : List String) (fieldCount : Nat) (body : Expr) : String × String :=
  let names := (List.range fieldCount).map fun i => binderName (ctx.length + i)
  (joinWith ", " names, pretty (names.reverse ++ ctx) body)

def _root_.Noema.Expr.pretty (e : Expr) : String := Noema.Project.pretty [] e

def objectLine (id : ObjId) : SemObject → String
  | .type d =>
    let ctors := joinWith " | " (d.ctors.map fun c => if c.fields.isEmpty then c.name else s!"{c.name}({Ty.fmtList c.fields})")
    s!"type {id}" ++ (if d.arity = 0 then "" else s!"[{d.arity}]") ++ s!" = {ctors}"
  | .effect d => s!"effect {id} : {d.arg} -> {d.res}"
  | .defn d => s!"def {id}" ++ (if d.params = 0 then "" else s!"[{d.params}]") ++ s!" : {d.ty} =\n  {d.body.pretty}"
  | .machine m => s!"machine {id} : state {m.state}, {m.transitions.length} transitions, {m.invariants.length} invariants"
  | .prop p => s!"prop {id} : {reprStr p.role}"
  | .evidence e => s!"evidence {id} for {e.prop}"
  | .resource r => s!"resource {id} on {r.target}"
  | .note t _ => s!"note {id} on {t}"
  | .foreign d =>
    s!"foreign {id}({Ty.fmtList d.params}) : {d.res} = trusted C symbol {d.symbol} -- {d.trust}"
  | .mir v b => s!"mir {id} : format version {v}, {b.length} bytes (opaque)"
  | .spirv b => s!"spirv {id} : {b.length} bytes (opaque)"
  | .value d => s!"value {id} : {d.ty} = data value of {d.val.size} nodes"
  | .source d => s!"source {id} : {d.repo} {d.path} ({d.mode}, {d.bytes.length} bytes, sha256 {d.sha256})"
  | .census d => s!"census {id} : {d.repo} at {d.commit}, {d.entries.length} files"
  | .primitive d =>
    let fast := match d.fast with
      | none => "no fast path"
      | some (.prim p) => s!"fast path: kernel primitive {reprStr p}"
      | some (.foreign f) => s!"fast path: foreign {f}"
      | some (.intrinsic n) => s!"fast path: intrinsic {n}"
    let ev := match d.agreement with
      | none => "no agreement evidence"
      | some a => s!"agreement claimed {a.status.name}"
    s!"primitive {id} : {d.ref.ty} =
  {d.ref.body.pretty}
  -- reference definition is the meaning; {fast}; {ev}"
  | .cmdschema d =>
    let cmds := d.commands.map fun c =>
      s!"{c.name}({", ".intercalate (c.fields.map fun f => f.name ++ " : " ++ (match f.ty with | .int => "int" | .str => "str" | .path => "path"))})"
    s!"cmdschema {id} : {"; ".intercalate cmds} -- a policy over it is applied by the command gate"
  | .tool d =>
    let holes := d.args.map fun a => String.join (a.map fun
      | .lit s => s
      | .inPath => "<in>"
      | .outPath => "<out>"
      | .str cs n => s!"<str:{reprStr cs}<={n}>")
    s!"tool {id} = {d.name} sha256 {d.sha256} -- args [{" ".intercalate holes}], inputs {d.inputs}, outputs {d.outputs}, readRoots {d.readRoots}, " ++
      s!"processes <= {d.maxProcs}, pinned children {d.children.map (·.1)}, " ++
      s!"toolchain tree {(match d.tree with | none => "none" | some t => s!"{t.files.length} files, {Noema.Tool.treeBytes t} bytes, binary {t.exe}{if t.execWork then ", may run what it writes" else ""}")}, " ++
      s!"tier {(match d.tier with | .appContainer => "appContainer" | .container i g => s!"container {i}@sha256:{g}")}, " ++
      s!"limits {d.limits.memoryMb} MB / {d.limits.cpuMs} ms cpu / {d.limits.wallMs} ms wall; run needs host.tool.run scoped to {id}"

/-- Full textual projection of a snapshot. -/
def _root_.Noema.Snapshot.toText (s : Snapshot) : String :=
  joinWith "\n\n" (s.entries.map fun (id, o) => objectLine id o)

/-- Host effects reachable from an object (its authority footprint). -/
def _root_.Noema.Snapshot.hostAuthority (s : Snapshot) (id : ObjId) : List ObjId :=
  (s.closure [id]).filter fun x => x.startsWith "host." && (match s.get? x with | some (.effect _) => true | _ => x.startsWith "host.")

def section_ (title : String) (lines : List String) : String :=
  if lines.isEmpty then "" else s!"## {title}\n\n" ++ joinWith "\n" lines ++ "\n\n"

/-- Generated Markdown documentation for a snapshot. `status` supplies
verification statuses for propositions (from the revision's summary). -/
def _root_.Noema.Snapshot.toMarkdown (s : Snapshot) (title : String) (status : List (PropId × VStatus) := []) : String :=
  let pick (f : ObjId → SemObject → Option String) := s.entries.filterMap fun (id, o) => f id o
  let types := pick fun id o => match o with
    | .type d => some (s!"- `{id}`: " ++ joinWith " | " (d.ctors.map fun c => s!"`{c.name}`({Ty.fmtList c.fields})"))
    | _ => none
  let effs := pick fun id o => match o with
    | .effect d => some (s!"- `{id}`: `{d.arg}` → `{d.res}`" ++ (if id.startsWith "host." then " (host authority)" else ""))
    | _ => none
  let defs := pick fun id o => match o with
    | .defn d =>
      let deps := (s.depsOf id).eraseDups
      let auth := s.hostAuthority id
      some (s!"### `{id}`\n\n- type: `{d.ty}`\n- depends on: " ++ (if deps.isEmpty then "nothing" else joinWith ", " (deps.map fun x => s!"`{x}`")) ++
        "\n- host authority reachable: " ++ (if auth.isEmpty then "none" else joinWith ", " (auth.map fun x => s!"`{x}`")) ++
        s!"\n\n```\n{d.body.pretty}\n```\n")
    | _ => none
  let machines := pick fun id o => match o with
    | .machine m =>
      some (s!"### `{id}`\n\n- state type: `{m.state}`\n- transitions: " ++
        joinWith ", " (m.transitions.map fun t => s!"`{t.name}({t.param})`" ++ (if t.eff.isEmpty then "" else s!" effects {t.eff}")) ++
        s!"\n- invariants: {m.invariants.length} (runtime-enforced on every transition)\n")
    | _ => none
  let props := pick fun id o => match o with
    | .prop p =>
      let st := match status.lookup id with | some v => v.name | none => "unresolved"
      some s!"- `{id}` ({reprStr p.role}): **{st}**"
    | _ => none
  s!"# {title}\n\n" ++ section_ "Types" types ++ section_ "Effects" effs ++ section_ "Definitions" defs ++
    section_ "State machines" machines ++ section_ "Propositions" props

/-- Dependency graph in DOT format. -/
def _root_.Noema.Snapshot.toDot (s : Snapshot) : String :=
  let nodes := s.entries.map fun (id, o) => s!"  {Json.quote id} [label={Json.quote (id ++ "\n" ++ o.kind)}];"
  let edges := (s.entries.map fun (id, o) => (o.deps.eraseDups.map fun d => s!"  {Json.quote id} -> {Json.quote d};")).flatten
  "digraph noema {\n" ++ joinWith "\n" (nodes ++ edges) ++ "\n}\n"

end Noema.Project
