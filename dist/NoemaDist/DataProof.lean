import NoemaDist.Data
import NoemaDist.Toolchain
import NoemaShell.Ignore

/-! File certificates for the literal exclusion language, stable Lean selectors and
plain UTF-8 data. The caller supplies Git bytes, the authenticated snapshot and
the actual ordered outputs of the step. The check compares objects structurally.
A digest only addresses an object, it never establishes equality. -/

namespace NoemaDist.DataProof
open Noema Noema.Layer1 NoemaShell
open DataFormats

abbrev Objects := List (ObjId × SemObject)

def policyObjects (bytes : ByteArray) (v : ValueDecl) : Objects :=
  Ignore.types ++ [(Ignore.key (Hash.sha256HexBA bytes),.value v)]

def selectionObjects (bytes : ByteArray) (v : ValueDecl) : Objects :=
  [(Toolchain.typeId,Toolchain.schema),(Toolchain.key (Hash.sha256HexBA bytes),.value v)]

def textObjects (bytes : ByteArray) (layout : ValueDecl) (val : DataVal) : Objects :=
  Document.types .text ++
    [(Document.sourceKey .text (Hash.sha256HexBA bytes),.value layout),
     (Document.key .text (Hash.sha256HexBA bytes),.value ⟨.adt Oracle.valueId [],val⟩)]

/-- Each output has its declared role at the live key. Check values in the
actual program, including type declarations shared with other files. -/
structure Live (snap : Snapshot) (ids : List ObjId) (os : Objects) : Prop where
  keys : ids = os.map Prod.fst
  lookup : ∀ e ∈ os, snap.get? e.1 = some e.2
  typed : ∀ e ∈ os, ∀ d, e.2 = .value d → ValTy snap.toProgram d.val.toValue d.ty

private def prove? (P : Prop) [Decidable P] : Option (PLift P) :=
  if h : P then some ⟨h⟩ else none

private def found? {α : Type} (x : Option α) : Option {a // x = some a} :=
  match x with
  | some a => some ⟨a,rfl⟩
  | none => none

private def wellTyped (snap : Snapshot) : SemObject → Bool
  | .value d => DataVal.check snap.toProgram d.ty d.val
  | .type _ => true
  | _ => false

private def live? (snap : Snapshot) (ids : List ObjId) (os : Objects) :
    Option (PLift (Live snap ids os)) := do
  let ⟨keys⟩ ← prove? (ids = os.map Prod.fst)
  let ⟨lookup⟩ ← prove? (os.all (fun e => decide (snap.get? e.1 = some e.2)) = true)
  let ⟨types⟩ ← prove? (os.all (fun e => wellTyped snap e.2) = true)
  return ⟨⟨keys, fun e he => of_decide_eq_true (List.all_eq_true.mp lookup e he), by
    intro e he d h
    have ok := List.all_eq_true.mp types e he
    rw [h] at ok
    exact DataVal.check_sound ok⟩⟩

def reader? : String → Option SourceElaborator
  | "elaborator:repository-ignore" => some Ignore.elaborator
  | "elaborator:lean-toolchain" => Toolchain.plugin.elaborators.head?
  | "elaborator:data" => DataFormats.Repository.plugin.elaborators.head?
  | _ => none

/-- The registered reader produces these objects at strict meaning without
depending on any repository lookup. -/
def Reads (plugin path : String) (bytes : ByteArray) (os : Objects) : Prop :=
  ∃ r, reader? plugin = some r ∧ ∀ inputs, ∃ reason,
    r.read inputs path bytes = pure (.ok ⟨os,.meaning,reason⟩)

private theorem ok {α : Type} {x : Except String α} {a : α} (h : x.toOption = some a) :
    x = .ok a := by
  cases x <;> simp_all [Except.toOption]

private theorem ignoreReads {path : String} {bytes : ByteArray} {p : Ignore.Policy} {v : ValueDecl}
    (read : (Ignore.parse bytes).toOption = some (p,v))
    (render : (Ignore.render v).toOption = some bytes) :
    Reads "elaborator:repository-ignore" path bytes
      (policyObjects bytes v) := by
  refine ⟨Ignore.elaborator, rfl, fun _ => ?_⟩
  simp only [Ignore.elaborator, ok read, ok render, bind, Except.bind, beq_self_eq_true, ↓reduceIte]
  exact ⟨_,rfl⟩

private theorem toolchainReads {path : String} {bytes : ByteArray} {v : ValueDecl}
    (read : (Toolchain.read bytes).toOption = some (v,true)) :
    Reads "elaborator:lean-toolchain" path bytes (selectionObjects bytes v) := by
  unfold Reads
  simp only [reader?, Toolchain.plugin, List.head?_cons, Option.some.injEq]
  refine ⟨_,rfl,fun _ => ?_⟩
  simp only [ok read, bind, Except.bind]
  exact ⟨_,rfl⟩

private theorem textReads {path : String} {bytes : ByteArray} {os : Objects}
    (format : Document.Format.ofPath path = some .text)
    (ordinary : path.startsWith Oracle.root = false)
    (read : (Document.objects .text bytes).toOption = some os) :
    Reads "elaborator:data" path bytes os := by
  unfold Reads
  simp only [reader?, DataFormats.Repository.plugin, List.head?_cons, Option.some.injEq]
  refine ⟨_,rfl,fun _ => ?_⟩
  simp only [format, ordinary, ok read, bind, Except.bind, Bool.and_false]
  exact ⟨_,rfl⟩

/-- The same writer called during ingest. Expectation declarations have their
own reader and cannot obtain a plain text certificate. -/
def write (snap : Snapshot) (path plugin sha : String) : Option ByteArray := do
  let reader ← reader? plugin
  guard (reader.claims path && plugin == "elaborator:" ++ reader.name)
  (← reader.writer snap path sha).toOption

/-- Rule names decoded from the stored policy, preserving the file/directory
distinction. Leading slash is spelling only. -/
def paths (lines : List DataVal) (directory : Bool) : List String :=
  lines.filterMap fun row => match row with
    | .con _ 2 [.lit (.str p),.lit (.bool _),.lit (.bool dir),.lit (.str _)] =>
      if directory == dir then some p else none
    | _ => none

private def sameMembers (xs ys : List String) : Bool :=
  xs.all ys.contains && ys.all xs.contains

private theorem members {xs ys : List String} (h : sameMembers xs ys) (p : String) :
    p ∈ xs ↔ p ∈ ys := by
  simp only [sameMembers, Bool.and_eq_true, List.all_eq_true, List.contains_iff_mem] at h
  exact ⟨h.1 p, h.2 p⟩

/-- Literal policy matching at each traversal step and subtree rejection for
every possible path, including paths absent from the current inventory. -/
structure PolicyMeaning (policy : Ignore.Policy) (lines : List DataVal) : Prop where
  skip : ∀ p dir, policy.skip p dir = true ↔ p ∈ paths lines dir
  subtree : ∀ p, policy.excludesSubtree p = true ↔
    ∃ d ∈ paths lines true, p = d ∨ p.startsWith (d ++ "/") = true

private def policy? (policy : Ignore.Policy) (lines : List DataVal) :
    Option (PLift (PolicyMeaning policy lines)) := do
  let ⟨files⟩ ← prove? (sameMembers policy.files.toList (paths lines false) = true)
  let ⟨dirs⟩ ← prove? (sameMembers policy.dirs.toList (paths lines true) = true)
  return ⟨⟨by
    intro p dir
    cases dir
    · simpa [Ignore.Policy.skip, Std.HashSet.contains_iff_mem] using members files p
    · simpa [Ignore.Policy.skip, Std.HashSet.contains_iff_mem] using members dirs p,
    by
      intro p
      simp only [Ignore.Policy.excludesSubtree, List.any_eq_true, Bool.or_eq_true,
        beq_iff_eq, members dirs]⟩⟩

/-- A plain text value consists of lines of Unicode scalars. CRLF counts
once. A final terminator does not introduce a phantom empty row. -/
def textLines (s : String) : List String :=
  let t := (s.replace "\r\n" "\n").replace "\r" "\n"
  let xs := t.splitOn "\n"
  if t.isEmpty || t.endsWith "\n" then xs.dropLast else xs

def strings : DataFormats.Value → Option (List String)
  | .arr rows => rows.mapM fun v => match v with
    | .str s => some s
    | _ => none
  | _ => none

def textValue (s : String) : DataFormats.Value :=
  .arr ((textLines s).map DataFormats.Value.str)

def selection (a b c : Nat) (ending : String) : ValueDecl :=
  ⟨.adt Toolchain.typeId [], .con Toolchain.typeId 0 [
    strD "leanprover", strD "lean4", natD a, natD b, natD c, strD ending,
    strD Lean.versionString, .lit (.bool true)]⟩

/-- Interpretation and reconstruction witnesses, separately for each grammar.
The reader's output table includes schema objects in their production order. -/
inductive Meaning (snap : Snapshot) (path : String) (bytes : ByteArray)
    (ids exclusions : List String) (raw : String) : String → Prop where
  | policy (p : Ignore.Policy) (v : ValueDecl) (bom : Bool) (rows : DataVal) (lines : List DataVal)
      (read : (Ignore.parse bytes).toOption = some (p,v))
      (rules : p.rules = exclusions)
      (model : v = ⟨.adt Ignore.doc [],.con Ignore.doc 0 [.lit (.bool bom),rows]⟩)
      (decode : SourceSeq.unpack rows = some lines)
      (matchesPolicy : PolicyMeaning p lines)
      (elaborates : Reads "elaborator:repository-ignore" path bytes
        (policyObjects bytes v))
      (live : Live snap ids (policyObjects bytes v)) :
      Meaning snap path bytes ids exclusions raw "elaborator:repository-ignore"
  | toolchain (a b c : Nat) (ending : String)
      (eol : ending ∈ ["", "\n", "\r\n"])
      (source : raw = s!"leanprover/lean4:v{a}.{b}.{c}{ending}")
      (selected : s!"{a}.{b}.{c}" = Lean.versionString)
      (read : (Toolchain.read bytes).toOption = some (selection a b c ending,true))
      (elaborates : Reads "elaborator:lean-toolchain" path bytes
        (selectionObjects bytes (selection a b c ending)))
      (live : Live snap ids (selectionObjects bytes (selection a b c ending))) :
      Meaning snap path bytes ids exclusions raw "elaborator:lean-toolchain"
  | text (layout : ValueDecl) (val : DataVal)
      (format : Document.Format.ofPath path = some .text)
      (ordinary : path.startsWith Oracle.root = false)
      (encoded : Oracle.encode 260 (textValue raw) = some val)
      (decoded : (Oracle.decode 260 val).bind strings = some (textLines raw))
      (render : Document.writeText layout (textValue raw) = some bytes)
      (read : (Document.objects .text bytes).toOption = some (textObjects bytes layout val))
      (elaborates : Reads "elaborator:data" path bytes (textObjects bytes layout val))
      (live : Live snap ids (textObjects bytes layout val)) :
      Meaning snap path bytes ids exclusions raw "elaborator:data"

private def ignore? (snap : Snapshot) (path : String) (bytes : ByteArray)
    (ids exclusions : List String) (raw : String) :
    Option (PLift (Meaning snap path bytes ids exclusions raw "elaborator:repository-ignore")) := do
  let ⟨(p,v),read⟩ ← found? (Ignore.parse bytes).toOption
  let ⟨render⟩ ← prove? ((Ignore.render v).toOption = some bytes)
  let ⟨rules⟩ ← prove? (p.rules = exclusions)
  let .con _ 0 [.lit (.bool bom),rows] := v.val | none
  let ⟨model⟩ ← prove? (v = ⟨.adt Ignore.doc [],.con Ignore.doc 0 [.lit (.bool bom),rows]⟩)
  let ⟨lines,decode⟩ ← found? (SourceSeq.unpack rows)
  let ⟨matchesPolicy⟩ ← policy? p lines
  let ⟨live⟩ ← live? snap ids (policyObjects bytes v)
  return ⟨.policy p v bom rows lines read rules model decode matchesPolicy (ignoreReads read render) live⟩

private def toolchain? (snap : Snapshot) (path : String) (bytes : ByteArray)
    (ids exclusions : List String) (raw : String) :
    Option (PLift (Meaning snap path bytes ids exclusions raw "elaborator:lean-toolchain")) := do
  let (v,_) ← (Toolchain.read bytes).toOption
  let .con _ 0 [_,_,.lit (.int x),.lit (.int y),.lit (.int z),.lit (.str ending),_,_] := v.val | none
  let (a,b,c) := (x.toNat,y.toNat,z.toNat)
  let ⟨eol⟩ ← prove? (ending ∈ ["", "\n", "\r\n"])
  let ⟨source⟩ ← prove? (raw = s!"leanprover/lean4:v{a}.{b}.{c}{ending}")
  let ⟨selected⟩ ← prove? (s!"{a}.{b}.{c}" = Lean.versionString)
  let ⟨read⟩ ← prove? ((Toolchain.read bytes).toOption = some (selection a b c ending,true))
  let ⟨live⟩ ← live? snap ids (selectionObjects bytes (selection a b c ending))
  return ⟨.toolchain a b c ending eol source selected read (toolchainReads read) live⟩

private def text? (snap : Snapshot) (path : String) (bytes : ByteArray)
    (ids exclusions : List String) (raw : String) :
    Option (PLift (Meaning snap path bytes ids exclusions raw "elaborator:data")) := do
  let ⟨.text,format⟩ ← found? (Document.Format.ofPath path) | none
  let ⟨ordinary⟩ ← prove? (path.startsWith Oracle.root = false)
  let (layout,_) ← (Document.readText bytes).toOption
  let ⟨val,encoded⟩ ← found? (Oracle.encode 260 (textValue raw))
  let ⟨decoded⟩ ← prove? ((Oracle.decode 260 val).bind strings = some (textLines raw))
  let ⟨render⟩ ← prove? (Document.writeText layout (textValue raw) = some bytes)
  let os := textObjects bytes layout val
  let ⟨read⟩ ← prove? ((Document.objects .text bytes).toOption = some os)
  let ⟨live⟩ ← live? snap ids os
  return ⟨.text layout val format ordinary encoded decoded render read (textReads format ordinary read) live⟩

def Corresponds (snap : Snapshot) (path plugin : String) (bytes : ByteArray)
    (ids exclusions : List String) : Prop :=
  write snap path plugin (Hash.sha256HexBA bytes) = some bytes ∧
  ∃ raw, String.fromUTF8? bytes = some raw ∧ raw.toUTF8 = bytes ∧
    Meaning snap path bytes ids exclusions raw plugin

private def certificate? (snap : Snapshot) (path plugin : String) (bytes : ByteArray)
    (ids exclusions : List String) :
    Option (PLift (Corresponds snap path plugin bytes ids exclusions)) := do
  let ⟨raw,utf8⟩ ← found? (String.fromUTF8? bytes)
  let ⟨roundTrip⟩ ← prove? (raw.toUTF8 = bytes)
  let ⟨writer⟩ ← prove? (write snap path plugin (Hash.sha256HexBA bytes) = some bytes)
  let ⟨meaning⟩ ← (match plugin with
    | "elaborator:repository-ignore" => ignore? snap path bytes ids exclusions raw
    | "elaborator:lean-toolchain" => toolchain? snap path bytes ids exclusions raw
    | "elaborator:data" => text? snap path bytes ids exclusions raw
    | _ => none : Option (PLift (Meaning snap path bytes ids exclusions raw plugin)))
  return ⟨writer,raw,utf8,roundTrip,meaning⟩

def check (snap : Snapshot) (path plugin : String) (bytes : ByteArray)
    (ids exclusions : List String) : Bool :=
  (certificate? snap path plugin bytes ids exclusions).isSome

theorem check_sound {snap : Snapshot} {path plugin : String} {bytes : ByteArray}
    {ids exclusions : List String} (h : check snap path plugin bytes ids exclusions = true) :
    Corresponds snap path plugin bytes ids exclusions := by
  exact ((certificate? snap path plugin bytes ids exclusions).get h).down

end NoemaDist.DataProof
