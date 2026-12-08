import RustMir.Codec
/-!
# NMRX v1: the data model, its decoder and encoder (WG-6440)

One Lean type per construct of `plugins/rust/mir-export/FORMAT.md`, with an encoder `X.enc : X → ByteArray`
and a decoder `X.dec : D X`, and for each pair the instance `Dc X.enc X.dec`: `X.dec` reads back exactly
what `X.enc` wrote (see `RustMir.Codec`).  Indices (into the strings, spans, defs, types, consts and allocs
tables, and locals and blocks) are plain numbers (`Ix`); the whole file is `RustMir.Blob`.

Where FORMAT.md fixes a closed set of codes, the field is a `Fin n` and a byte outside the set is a refusal
that names the construct and the offset.  A tag byte no construct has is `badTag`.
-/
set_option linter.unusedSimpArgs false

namespace RustMir

/-- An index into one of the blob's tables, or a local, block, field or variant number. -/
abbrev Ix := Nat

/-! ## Shared pieces (section 3) -/

/-- A generic argument: a lifetime placeholder, a type or a const (3.1). -/
inductive GArg where
  | lifetime
  | ty (t : Ix)
  | const (c : Ix)

def GArg.enc : GArg → ByteArray
  | .lifetime => byteE 0
  | .ty t => byteE 1 ++ lebE t
  | .const c => byteE 2 ++ lebE c

def GArg.dec : D GArg := do
  match (← byteD) with
  | 0 => pure .lifetime
  | 1 => do let t ← lebD; pure (.ty t)
  | 2 => do let c ← lebD; pure (.const c)
  | t => badTag "generic argument" t

instance : Dc GArg.enc GArg.dec where law := by rt [GArg.enc, GArg.dec]

/-- An associated-type value or a projection term: a type or a const (3.2). -/
inductive Term where
  | ty (t : Ix)
  | const (c : Ix)

def Term.enc : Term → ByteArray
  | .ty t => byteE 1 ++ lebE t
  | .const c => byteE 2 ++ lebE c

def Term.dec : D Term := do
  match (← byteD) with
  | 1 => do let t ← lebD; pure (.ty t)
  | 2 => do let c ← lebD; pure (.const c)
  | t => badTag "term" t

instance : Dc Term.enc Term.dec where law := by rt [Term.enc, Term.dec]

/-- A span: file name (string), first line and column, last line and column. -/
structure Span where
  file : Ix
  lineLo : Nat
  colLo : Nat
  lineHi : Nat
  colHi : Nat

def Span.enc (s : Span) : ByteArray :=
  lebE s.file ++ lebE s.lineLo ++ lebE s.colLo ++ lebE s.lineHi ++ lebE s.colHi

def Span.dec : D Span := do
  let file ← lebD
  let lineLo ← lebD
  let colLo ← lebD
  let lineHi ← lebD
  let colHi ← lebD
  pure { file, lineLo, colLo, lineHi, colHi }

instance : Dc Span.enc Span.dec where law := by rt [Span.enc, Span.dec]

/-- A def reference (3.3): def-kind code, class (0 local, 1 ingest, 2 std model, 3 effect, 4 foreign),
crate name, unique path and display path (strings). -/
structure DefRef where
  kind : Fin 32
  cls : Fin 5
  crate : Ix
  path : Ix
  display : Ix

def DefRef.enc (d : DefRef) : ByteArray :=
  finE d.kind ++ finE d.cls ++ lebE d.crate ++ lebE d.path ++ lebE d.display

def DefRef.dec : D DefRef := do
  let kind ← finD 32
  let cls ← finD 5
  let crate ← lebD
  let path ← lebD
  let display ← lebD
  pure { kind, cls, crate, path, display }

instance : Dc DefRef.enc DefRef.dec where law := by rt [DefRef.enc, DefRef.dec]

/-- A predicate of a `dyn` type (3.4, tag 16). -/
inductive DynPred where
  | trait (d : Ix) (args : List GArg)
  | proj (d : Ix) (args : List GArg) (t : Term)
  | auto (d : Ix)

def DynPred.enc : DynPred → ByteArray
  | .trait d a => byteE 0 ++ lebE d ++ listE GArg.enc a
  | .proj d a t => byteE 1 ++ lebE d ++ listE GArg.enc a ++ Term.enc t
  | .auto d => byteE 2 ++ lebE d

def DynPred.dec : D DynPred := do
  match (← byteD) with
  | 0 => do let d ← lebD; let a ← listD GArg.dec; pure (.trait d a)
  | 1 => do let d ← lebD; let a ← listD GArg.dec; let t ← Term.dec; pure (.proj d a t)
  | 2 => do let d ← lebD; pure (.auto d)
  | t => badTag "dyn predicate" t

instance : Dc DynPred.enc DynPred.dec where law := by rt [DynPred.enc, DynPred.dec]

/-- A type of the types table (3.4). -/
inductive Ty where
  | bool
  | char
  | sint (k : Fin 6)
  | uint (k : Fin 6)
  | float (k : Fin 4)
  | adt (d : Ix) (args : List GArg)
  | foreignTy (d : Ix)
  | str
  | array (t : Ix) (len : Ix)
  | pattern (t : Ix)
  | slice (t : Ix)
  | rawPtr (isMut : Bool) (t : Ix)
  | ref (isMut : Bool) (t : Ix)
  | fnItem (d : Ix) (args : List GArg)
  | fnPtr (unsafe_ : Bool) (variadic : Bool) (abi : Ix) (tys : List Ix)
  | unsafeBinder
  | dyn (preds : List DynPred)
  | closure (d : Ix) (args : List GArg)
  | coroutineClosure (d : Ix) (args : List GArg)
  | coroutine (d : Ix) (args : List GArg)
  | coroutineWitness (d : Ix) (args : List GArg)
  | never
  | tuple (tys : List Ix)
  | alias (kind : Fin 4) (d : Ix) (args : List GArg)
  | param (index : Nat) (name : Ix)
  | bound
  | placeholder
  | infer
  | error

def Ty.enc : Ty → ByteArray
  | .bool => byteE 0
  | .char => byteE 1
  | .sint k => byteE 2 ++ finE k
  | .uint k => byteE 3 ++ finE k
  | .float k => byteE 4 ++ finE k
  | .adt d a => byteE 5 ++ lebE d ++ listE GArg.enc a
  | .foreignTy d => byteE 6 ++ lebE d
  | .str => byteE 7
  | .array t n => byteE 8 ++ lebE t ++ lebE n
  | .pattern t => byteE 9 ++ lebE t
  | .slice t => byteE 10 ++ lebE t
  | .rawPtr m t => byteE 11 ++ boolE m ++ lebE t
  | .ref m t => byteE 12 ++ boolE m ++ lebE t
  | .fnItem d a => byteE 13 ++ lebE d ++ listE GArg.enc a
  | .fnPtr u v abi tys => byteE 14 ++ boolE u ++ boolE v ++ lebE abi ++ listE lebE tys
  | .unsafeBinder => byteE 15
  | .dyn ps => byteE 16 ++ listE DynPred.enc ps
  | .closure d a => byteE 17 ++ lebE d ++ listE GArg.enc a
  | .coroutineClosure d a => byteE 18 ++ lebE d ++ listE GArg.enc a
  | .coroutine d a => byteE 19 ++ lebE d ++ listE GArg.enc a
  | .coroutineWitness d a => byteE 20 ++ lebE d ++ listE GArg.enc a
  | .never => byteE 21
  | .tuple tys => byteE 22 ++ listE lebE tys
  | .alias k d a => byteE 23 ++ finE k ++ lebE d ++ listE GArg.enc a
  | .param i n => byteE 24 ++ lebE i ++ lebE n
  | .bound => byteE 25
  | .placeholder => byteE 26
  | .infer => byteE 27
  | .error => byteE 28

def Ty.dec : D Ty := do
  match (← byteD) with
  | 0 => pure .bool
  | 1 => pure .char
  | 2 => do let k ← finD 6; pure (.sint k)
  | 3 => do let k ← finD 6; pure (.uint k)
  | 4 => do let k ← finD 4; pure (.float k)
  | 5 => do let d ← lebD; let a ← listD GArg.dec; pure (.adt d a)
  | 6 => do let d ← lebD; pure (.foreignTy d)
  | 7 => pure .str
  | 8 => do let t ← lebD; let n ← lebD; pure (.array t n)
  | 9 => do let t ← lebD; pure (.pattern t)
  | 10 => do let t ← lebD; pure (.slice t)
  | 11 => do let m ← boolD; let t ← lebD; pure (.rawPtr m t)
  | 12 => do let m ← boolD; let t ← lebD; pure (.ref m t)
  | 13 => do let d ← lebD; let a ← listD GArg.dec; pure (.fnItem d a)
  | 14 => do
    let u ← boolD
    let v ← boolD
    let abi ← lebD
    let tys ← listD lebD
    pure (.fnPtr u v abi tys)
  | 15 => pure .unsafeBinder
  | 16 => do let ps ← listD DynPred.dec; pure (.dyn ps)
  | 17 => do let d ← lebD; let a ← listD GArg.dec; pure (.closure d a)
  | 18 => do let d ← lebD; let a ← listD GArg.dec; pure (.coroutineClosure d a)
  | 19 => do let d ← lebD; let a ← listD GArg.dec; pure (.coroutine d a)
  | 20 => do let d ← lebD; let a ← listD GArg.dec; pure (.coroutineWitness d a)
  | 21 => pure .never
  | 22 => do let tys ← listD lebD; pure (.tuple tys)
  | 23 => do let k ← finD 4; let d ← lebD; let a ← listD GArg.dec; pure (.alias k d a)
  | 24 => do let i ← lebD; let n ← lebD; pure (.param i n)
  | 25 => pure .bound
  | 26 => pure .placeholder
  | 27 => pure .infer
  | 28 => pure .error
  | t => badTag "type" t

instance : Dc Ty.enc Ty.dec where law := by rt [Ty.enc, Ty.dec]

/-- A valtree (3.5): a leaf of `size` bytes with its bits, a branch of consts, or an opaque value. -/
inductive ValTree where
  | leaf (size : UInt8) (bits : Nat)
  | branch (cs : List Ix)
  | other

def ValTree.enc : ValTree → ByteArray
  | .leaf s b => byteE 0 ++ byteE s ++ lebE b
  | .branch cs => byteE 1 ++ listE lebE cs
  | .other => byteE 2

def ValTree.dec : D ValTree := do
  match (← byteD) with
  | 0 => do let s ← byteD; let b ← lebD; pure (.leaf s b)
  | 1 => do let cs ← listD lebD; pure (.branch cs)
  | 2 => pure .other
  | t => badTag "valtree" t

instance : Dc ValTree.enc ValTree.dec where law := by rt [ValTree.enc, ValTree.dec]

/-- A const of the consts table (3.5). -/
inductive Const where
  | value (t : Ix) (v : ValTree)
  | param (index : Nat) (name : Ix)
  | unevaluated (d : Ix) (args : List GArg)
  | infer
  | bound
  | placeholder
  | error
  | expr

def Const.enc : Const → ByteArray
  | .value t v => byteE 0 ++ lebE t ++ ValTree.enc v
  | .param i n => byteE 1 ++ lebE i ++ lebE n
  | .unevaluated d a => byteE 2 ++ lebE d ++ listE GArg.enc a
  | .infer => byteE 3
  | .bound => byteE 4
  | .placeholder => byteE 5
  | .error => byteE 6
  | .expr => byteE 7

def Const.dec : D Const := do
  match (← byteD) with
  | 0 => do let t ← lebD; let v ← ValTree.dec; pure (.value t v)
  | 1 => do let i ← lebD; let n ← lebD; pure (.param i n)
  | 2 => do let d ← lebD; let a ← listD GArg.dec; pure (.unevaluated d a)
  | 3 => pure .infer
  | 4 => pure .bound
  | 5 => pure .placeholder
  | 6 => pure .error
  | 7 => pure .expr
  | t => badTag "const" t

instance : Dc Const.enc Const.dec where law := by rt [Const.enc, Const.dec]

/-- An alloc of the allocs table (3.6): static data referenced by constants. -/
inductive Alloc where
  | memory (mutable : Bool) (align : Nat) (bytes : ByteArray) (uninit : List (Nat × Nat))
      (relocs : List (Nat × Ix))
  | static (d : Ix) (isMut : Bool)
  | function (d : Ix) (args : List GArg)
  | vtable (t : Ix)
  | typeId
  | deep

def Alloc.enc : Alloc → ByteArray
  | .memory m a b u r =>
    byteE 0 ++ boolE m ++ lebE a ++ bytesE b ++ listE (pairE lebE lebE) u ++ listE (pairE lebE lebE) r
  | .static d m => byteE 1 ++ lebE d ++ boolE m
  | .function d a => byteE 2 ++ lebE d ++ listE GArg.enc a
  | .vtable t => byteE 3 ++ lebE t
  | .typeId => byteE 4
  | .deep => byteE 9

def Alloc.dec : D Alloc := do
  match (← byteD) with
  | 0 => do
    let m ← boolD
    let a ← lebD
    let b ← bytesD
    let u ← listD (pairD lebD lebD)
    let r ← listD (pairD lebD lebD)
    pure (.memory m a b u r)
  | 1 => do let d ← lebD; let m ← boolD; pure (.static d m)
  | 2 => do let d ← lebD; let a ← listD GArg.dec; pure (.function d a)
  | 3 => do let t ← lebD; pure (.vtable t)
  | 4 => pure .typeId
  | 9 => pure .deep
  | t => badTag "alloc" t

instance : Dc Alloc.enc Alloc.dec where law := by rt [Alloc.enc, Alloc.dec]

/-! ## Generics (3.7) -/

/-- The kind of a generic parameter, with its flags. -/
inductive ParamKind where
  | lifetime
  | ty (hasDefault synthetic : Bool)
  | const (hasDefault : Bool)

def ParamKind.enc : ParamKind → ByteArray
  | .lifetime => byteE 0
  | .ty d s => byteE 1 ++ boolE d ++ boolE s
  | .const d => byteE 2 ++ boolE d

def ParamKind.dec : D ParamKind := do
  match (← byteD) with
  | 0 => pure .lifetime
  | 1 => do let d ← boolD; let s ← boolD; pure (.ty d s)
  | 2 => do let d ← boolD; pure (.const d)
  | t => badTag "generic parameter kind" t

instance : Dc ParamKind.enc ParamKind.dec where law := by rt [ParamKind.enc, ParamKind.dec]

structure Param where
  kind : ParamKind
  index : Nat
  name : Ix

def Param.enc (p : Param) : ByteArray := ParamKind.enc p.kind ++ lebE p.index ++ lebE p.name

def Param.dec : D Param := do
  let kind ← ParamKind.dec
  let index ← lebD
  let name ← lebD
  pure { kind, index, name }

instance : Dc Param.enc Param.dec where law := by rt [Param.enc, Param.dec]

/-- A where-clause. -/
inductive Pred where
  | trait (polarity : Fin 2) (d : Ix) (args : List GArg)
  | proj (d : Ix) (args : List GArg) (t : Term)
  /-- `a: b`, region ids as `FORMAT.md` 3.8 -/
  | regionOutlives (a b : Nat)
  | tyOutlives (t : Ix)
  | constArgHasType
  | wellFormed
  | constEvaluatable
  | hostEffect
  | unstableFeature

def Pred.enc : Pred → ByteArray
  | .trait p d a => byteE 0 ++ finE p ++ lebE d ++ listE GArg.enc a
  | .proj d a t => byteE 1 ++ lebE d ++ listE GArg.enc a ++ Term.enc t
  | .regionOutlives a b => byteE 2 ++ lebE a ++ lebE b
  | .tyOutlives t => byteE 3 ++ lebE t
  | .constArgHasType => byteE 4
  | .wellFormed => byteE 5
  | .constEvaluatable => byteE 6
  | .hostEffect => byteE 7
  | .unstableFeature => byteE 8

def Pred.dec : D Pred := do
  match (← byteD) with
  | 0 => do let p ← finD 2; let d ← lebD; let a ← listD GArg.dec; pure (.trait p d a)
  | 1 => do let d ← lebD; let a ← listD GArg.dec; let t ← Term.dec; pure (.proj d a t)
  | 2 => do let a ← lebD; let b ← lebD; pure (.regionOutlives a b)
  | 3 => do let t ← lebD; pure (.tyOutlives t)
  | 4 => pure .constArgHasType
  | 5 => pure .wellFormed
  | 6 => pure .constEvaluatable
  | 7 => pure .hostEffect
  | 8 => pure .unstableFeature
  | t => badTag "where-clause" t

instance : Dc Pred.enc Pred.dec where law := by rt [Pred.enc, Pred.dec]

structure Generics where
  parentCount : Nat
  params : List Param
  preds : List Pred

def Generics.enc (g : Generics) : ByteArray :=
  lebE g.parentCount ++ listE Param.enc g.params ++ listE Pred.enc g.preds

def Generics.dec : D Generics := do
  let parentCount ← lebD
  let params ← listD Param.dec
  let preds ← listD Pred.dec
  pure { parentCount, params, preds }

instance : Dc Generics.enc Generics.dec where law := by rt [Generics.enc, Generics.dec]

/-! ## Item records (section 4) -/

structure Field where
  name : Ix
  isPublic : Bool
  ty : Ix

def Field.enc (f : Field) : ByteArray := lebE f.name ++ boolE f.isPublic ++ lebE f.ty

def Field.dec : D Field := do
  let name ← lebD
  let isPublic ← boolD
  let ty ← lebD
  pure { name, isPublic, ty }

instance : Dc Field.enc Field.dec where law := by rt [Field.enc, Field.dec]

structure Variant where
  name : Ix
  ctor : Fin 3
  discr : Option Nat
  fields : List Field

def Variant.enc (v : Variant) : ByteArray :=
  lebE v.name ++ finE v.ctor ++ optE lebE v.discr ++ listE Field.enc v.fields

def Variant.dec : D Variant := do
  let name ← lebD
  let ctor ← finD 3
  let discr ← optD lebD
  let fields ← listD Field.dec
  pure { name, ctor, discr, fields }

instance : Dc Variant.enc Variant.dec where law := by rt [Variant.enc, Variant.dec]

/-- A struct, enum or union (4.1); `repr` is the bit set of FORMAT.md. -/
structure AdtDef where
  def_ : Ix
  kind : Fin 3
  repr : UInt8
  generics : Generics
  span : Ix
  variants : List Variant

def AdtDef.enc (a : AdtDef) : ByteArray :=
  lebE a.def_ ++ finE a.kind ++ byteE a.repr ++ Generics.enc a.generics ++ lebE a.span ++
    listE Variant.enc a.variants

def AdtDef.dec : D AdtDef := do
  let def_ ← lebD
  let kind ← finD 3
  let repr ← byteD
  let generics ← Generics.dec
  let span ← lebD
  let variants ← listD Variant.dec
  pure { def_, kind, repr, generics, span, variants }

instance : Dc AdtDef.enc AdtDef.dec where law := by rt [AdtDef.enc, AdtDef.dec]

/-- The trait an impl implements: the trait, its arguments (self type first), polarity, unsafety. -/
structure TraitRef where
  trait : Ix
  args : List GArg
  polarity : Fin 3
  unsafe_ : Bool

def TraitRef.enc (t : TraitRef) : ByteArray :=
  lebE t.trait ++ listE GArg.enc t.args ++ finE t.polarity ++ boolE t.unsafe_

def TraitRef.dec : D TraitRef := do
  let trait ← lebD
  let args ← listD GArg.dec
  let polarity ← finD 3
  let unsafe_ ← boolD
  pure { trait, args, polarity, unsafe_ }

instance : Dc TraitRef.enc TraitRef.dec where law := by rt [TraitRef.enc, TraitRef.dec]

/-- An associated item of an impl: the item, the trait item it implements, its type (associated types). -/
structure ImplItem where
  def_ : Ix
  traitItem : Option Ix
  value : Option Ix

def ImplItem.enc (i : ImplItem) : ByteArray :=
  lebE i.def_ ++ optE lebE i.traitItem ++ optE lebE i.value

def ImplItem.dec : D ImplItem := do
  let def_ ← lebD
  let traitItem ← optD lebD
  let value ← optD lebD
  pure { def_, traitItem, value }

instance : Dc ImplItem.enc ImplItem.dec where law := by rt [ImplItem.enc, ImplItem.dec]

structure ImplDef where
  def_ : Ix
  generics : Generics
  selfTy : Ix
  traitRef : Option TraitRef
  items : List ImplItem

def ImplDef.enc (i : ImplDef) : ByteArray :=
  lebE i.def_ ++ Generics.enc i.generics ++ lebE i.selfTy ++ optE TraitRef.enc i.traitRef ++
    listE ImplItem.enc i.items

def ImplDef.dec : D ImplDef := do
  let def_ ← lebD
  let generics ← Generics.dec
  let selfTy ← lebD
  let traitRef ← optD TraitRef.dec
  let items ← listD ImplItem.dec
  pure { def_, generics, selfTy, traitRef, items }

instance : Dc ImplDef.enc ImplDef.dec where law := by rt [ImplDef.enc, ImplDef.dec]

structure TraitItem where
  def_ : Ix
  hasDefault : Bool

def TraitItem.enc (i : TraitItem) : ByteArray := lebE i.def_ ++ boolE i.hasDefault

def TraitItem.dec : D TraitItem := do
  let def_ ← lebD
  let hasDefault ← boolD
  pure { def_, hasDefault }

instance : Dc TraitItem.enc TraitItem.dec where law := by rt [TraitItem.enc, TraitItem.dec]

structure TraitDef where
  def_ : Ix
  generics : Generics
  unsafe_ : Bool
  dynCompatible : Bool
  auto : Bool
  items : List TraitItem

def TraitDef.enc (t : TraitDef) : ByteArray :=
  lebE t.def_ ++ Generics.enc t.generics ++ boolE t.unsafe_ ++ boolE t.dynCompatible ++ boolE t.auto ++
    listE TraitItem.enc t.items

def TraitDef.dec : D TraitDef := do
  let def_ ← lebD
  let generics ← Generics.dec
  let unsafe_ ← boolD
  let dynCompatible ← boolD
  let auto ← boolD
  let items ← listD TraitItem.dec
  pure { def_, generics, unsafe_, dynCompatible, auto, items }

instance : Dc TraitDef.enc TraitDef.dec where law := by rt [TraitDef.enc, TraitDef.dec]

/-! ## Bodies (section 5) -/

/-- A projection of a place (5.1). -/
inductive Proj where
  | deref
  | field (index : Ix) (t : Ix)
  | index (loc : Ix)
  | constIndex (offset minLength : Nat) (fromEnd : Bool)
  | subslice (lo hi : Nat) (fromEnd : Bool)
  | downcast (variant : Ix)
  | opaqueCast (t : Ix)
  | unwrapBinder (t : Ix)

def Proj.enc : Proj → ByteArray
  | .deref => byteE 0
  | .field i t => byteE 1 ++ lebE i ++ lebE t
  | .index l => byteE 2 ++ lebE l
  | .constIndex o m e => byteE 3 ++ lebE o ++ lebE m ++ boolE e
  | .subslice a b e => byteE 4 ++ lebE a ++ lebE b ++ boolE e
  | .downcast v => byteE 5 ++ lebE v
  | .opaqueCast t => byteE 6 ++ lebE t
  | .unwrapBinder t => byteE 7 ++ lebE t

def Proj.dec : D Proj := do
  match (← byteD) with
  | 0 => pure .deref
  | 1 => do let i ← lebD; let t ← lebD; pure (.field i t)
  | 2 => do let l ← lebD; pure (.index l)
  | 3 => do let o ← lebD; let m ← lebD; let e ← boolD; pure (.constIndex o m e)
  | 4 => do let a ← lebD; let b ← lebD; let e ← boolD; pure (.subslice a b e)
  | 5 => do let v ← lebD; pure (.downcast v)
  | 6 => do let t ← lebD; pure (.opaqueCast t)
  | 7 => do let t ← lebD; pure (.unwrapBinder t)
  | t => badTag "place projection" t

instance : Dc Proj.enc Proj.dec where law := by rt [Proj.enc, Proj.dec]

/-- A place: a local and its projections. -/
structure Place where
  loc : Ix
  projs : List Proj

def Place.enc (p : Place) : ByteArray := lebE p.loc ++ listE Proj.enc p.projs

def Place.dec : D Place := do
  let loc ← lebD
  let projs ← listD Proj.dec
  pure { loc, projs }

instance : Dc Place.enc Place.dec where law := by rt [Place.enc, Place.dec]

/-- The value of a constant operand (5.2). -/
inductive ConstValue where
  | scalarInt (size : UInt8) (bits : Nat)
  | scalarPtr (alloc : Ix) (offset : Nat)
  | zeroSized
  | slice (alloc : Ix) (len : Nat)
  | indirect (alloc : Ix) (offset : Nat)

def ConstValue.enc : ConstValue → ByteArray
  | .scalarInt s b => byteE 0 ++ byteE s ++ lebE b
  | .scalarPtr a o => byteE 1 ++ lebE a ++ lebE o
  | .zeroSized => byteE 2
  | .slice a l => byteE 3 ++ lebE a ++ lebE l
  | .indirect a o => byteE 4 ++ lebE a ++ lebE o

def ConstValue.dec : D ConstValue := do
  match (← byteD) with
  | 0 => do let s ← byteD; let b ← lebD; pure (.scalarInt s b)
  | 1 => do let a ← lebD; let o ← lebD; pure (.scalarPtr a o)
  | 2 => pure .zeroSized
  | 3 => do let a ← lebD; let l ← lebD; pure (.slice a l)
  | 4 => do let a ← lebD; let o ← lebD; pure (.indirect a o)
  | t => badTag "constant value" t

instance : Dc ConstValue.enc ConstValue.dec where law := by rt [ConstValue.enc, ConstValue.dec]

/-- A constant operand (5.2). -/
inductive Constant where
  | typeLevel (t : Ix) (c : Ix)
  | unevaluated (t : Ix) (d : Ix) (args : List GArg) (promoted : Option Ix)
  | value (t : Ix) (v : ConstValue)

def Constant.enc : Constant → ByteArray
  | .typeLevel t c => byteE 0 ++ lebE t ++ lebE c
  | .unevaluated t d a p => byteE 1 ++ lebE t ++ lebE d ++ listE GArg.enc a ++ optE lebE p
  | .value t v => byteE 2 ++ lebE t ++ ConstValue.enc v

def Constant.dec : D Constant := do
  match (← byteD) with
  | 0 => do let t ← lebD; let c ← lebD; pure (.typeLevel t c)
  | 1 => do
    let t ← lebD
    let d ← lebD
    let a ← listD GArg.dec
    let p ← optD lebD
    pure (.unevaluated t d a p)
  | 2 => do let t ← lebD; let v ← ConstValue.dec; pure (.value t v)
  | t => badTag "constant" t

instance : Dc Constant.enc Constant.dec where law := by rt [Constant.enc, Constant.dec]

/-- An operand (5.2). -/
inductive Operand where
  | copy (p : Place)
  | move (p : Place)
  | const (c : Constant)
  | runtimeCheck (k : Fin 3)

def Operand.enc : Operand → ByteArray
  | .copy p => byteE 0 ++ Place.enc p
  | .move p => byteE 1 ++ Place.enc p
  | .const c => byteE 2 ++ Constant.enc c
  | .runtimeCheck k => byteE 3 ++ finE k

def Operand.dec : D Operand := do
  match (← byteD) with
  | 0 => do let p ← Place.dec; pure (.copy p)
  | 1 => do let p ← Place.dec; pure (.move p)
  | 2 => do let c ← Constant.dec; pure (.const c)
  | 3 => do let k ← finD 3; pure (.runtimeCheck k)
  | t => badTag "operand" t

instance : Dc Operand.enc Operand.dec where law := by rt [Operand.enc, Operand.dec]

/-- The kind of a cast rvalue (5.4); a pointer coercion carries its coercion and its source. -/
inductive CastKind where
  | exposeProvenance
  | withExposedProvenance
  | ptrCoercion (coercion : Fin 6) (source : Fin 2)
  | intToInt
  | floatToInt
  | floatToFloat
  | intToFloat
  | ptrToPtr
  | fnPtrToPtr
  | transmute
  | subtype

def CastKind.enc : CastKind → ByteArray
  | .exposeProvenance => byteE 0
  | .withExposedProvenance => byteE 1
  | .ptrCoercion c s => byteE 2 ++ finE c ++ finE s
  | .intToInt => byteE 3
  | .floatToInt => byteE 4
  | .floatToFloat => byteE 5
  | .intToFloat => byteE 6
  | .ptrToPtr => byteE 7
  | .fnPtrToPtr => byteE 8
  | .transmute => byteE 9
  | .subtype => byteE 10

def CastKind.dec : D CastKind := do
  match (← byteD) with
  | 0 => pure .exposeProvenance
  | 1 => pure .withExposedProvenance
  | 2 => do let c ← finD 6; let s ← finD 2; pure (.ptrCoercion c s)
  | 3 => pure .intToInt
  | 4 => pure .floatToInt
  | 5 => pure .floatToFloat
  | 6 => pure .intToFloat
  | 7 => pure .ptrToPtr
  | 8 => pure .fnPtrToPtr
  | 9 => pure .transmute
  | 10 => pure .subtype
  | t => badTag "cast" t

instance : Dc CastKind.enc CastKind.dec where law := by rt [CastKind.enc, CastKind.dec]

/-- The kind of an aggregate rvalue (5.4). -/
inductive AggKind where
  | array (elem : Ix)
  | tuple
  | adt (d : Ix) (variant : Ix) (args : List GArg) (activeField : Option Ix)
  | closure (d : Ix) (args : List GArg)
  | coroutine (d : Ix) (args : List GArg)
  | coroutineClosure (d : Ix) (args : List GArg)
  | rawPtr (t : Ix) (isMut : Bool)

def AggKind.enc : AggKind → ByteArray
  | .array t => byteE 0 ++ lebE t
  | .tuple => byteE 1
  | .adt d v a f => byteE 2 ++ lebE d ++ lebE v ++ listE GArg.enc a ++ optE lebE f
  | .closure d a => byteE 3 ++ lebE d ++ listE GArg.enc a
  | .coroutine d a => byteE 4 ++ lebE d ++ listE GArg.enc a
  | .coroutineClosure d a => byteE 5 ++ lebE d ++ listE GArg.enc a
  | .rawPtr t m => byteE 6 ++ lebE t ++ boolE m

def AggKind.dec : D AggKind := do
  match (← byteD) with
  | 0 => do let t ← lebD; pure (.array t)
  | 1 => pure .tuple
  | 2 => do
    let d ← lebD
    let v ← lebD
    let a ← listD GArg.dec
    let f ← optD lebD
    pure (.adt d v a f)
  | 3 => do let d ← lebD; let a ← listD GArg.dec; pure (.closure d a)
  | 4 => do let d ← lebD; let a ← listD GArg.dec; pure (.coroutine d a)
  | 5 => do let d ← lebD; let a ← listD GArg.dec; pure (.coroutineClosure d a)
  | 6 => do let t ← lebD; let m ← boolD; pure (.rawPtr t m)
  | t => badTag "aggregate" t

instance : Dc AggKind.enc AggKind.dec where law := by rt [AggKind.enc, AggKind.dec]

/-- An rvalue (5.4). -/
inductive Rvalue where
  | use (o : Operand)
  | repeat_ (o : Operand) (len : Ix)
  | ref (borrow : Fin 6) (p : Place)
  | threadLocalRef (d : Ix)
  | rawPtr (kind : Fin 3) (p : Place)
  | cast (k : CastKind) (o : Operand) (t : Ix)
  | binary (op : Fin 26) (a b : Operand)
  | unary (op : Fin 3) (o : Operand)
  | discriminant (p : Place)
  | aggregate (k : AggKind) (ops : List Operand)
  | copyForDeref (p : Place)
  | wrapUnsafeBinder (o : Operand) (t : Ix)

def Rvalue.enc : Rvalue → ByteArray
  | .use o => byteE 0 ++ Operand.enc o
  | .repeat_ o n => byteE 1 ++ Operand.enc o ++ lebE n
  | .ref b p => byteE 2 ++ finE b ++ Place.enc p
  | .threadLocalRef d => byteE 3 ++ lebE d
  | .rawPtr k p => byteE 4 ++ finE k ++ Place.enc p
  | .cast k o t => byteE 5 ++ CastKind.enc k ++ Operand.enc o ++ lebE t
  | .binary op a b => byteE 6 ++ finE op ++ Operand.enc a ++ Operand.enc b
  | .unary op o => byteE 7 ++ finE op ++ Operand.enc o
  | .discriminant p => byteE 8 ++ Place.enc p
  | .aggregate k ops => byteE 9 ++ AggKind.enc k ++ listE Operand.enc ops
  | .copyForDeref p => byteE 10 ++ Place.enc p
  | .wrapUnsafeBinder o t => byteE 11 ++ Operand.enc o ++ lebE t

def Rvalue.dec : D Rvalue := do
  match (← byteD) with
  | 0 => do let o ← Operand.dec; pure (.use o)
  | 1 => do let o ← Operand.dec; let n ← lebD; pure (.repeat_ o n)
  | 2 => do let b ← finD 6; let p ← Place.dec; pure (.ref b p)
  | 3 => do let d ← lebD; pure (.threadLocalRef d)
  | 4 => do let k ← finD 3; let p ← Place.dec; pure (.rawPtr k p)
  | 5 => do let k ← CastKind.dec; let o ← Operand.dec; let t ← lebD; pure (.cast k o t)
  | 6 => do
    let op ← finD 26
    let a ← Operand.dec
    let b ← Operand.dec
    pure (.binary op a b)
  | 7 => do let op ← finD 3; let o ← Operand.dec; pure (.unary op o)
  | 8 => do let p ← Place.dec; pure (.discriminant p)
  | 9 => do let k ← AggKind.dec; let ops ← listD Operand.dec; pure (.aggregate k ops)
  | 10 => do let p ← Place.dec; pure (.copyForDeref p)
  | 11 => do let o ← Operand.dec; let t ← lebD; pure (.wrapUnsafeBinder o t)
  | t => badTag "rvalue" t

instance : Dc Rvalue.enc Rvalue.dec where law := by rt [Rvalue.enc, Rvalue.dec]

/-- A statement's kind (5.3); every statement also has a span. -/
inductive StmtKind where
  | assign (p : Place) (r : Rvalue)
  | fakeRead (cause : Fin 5) (p : Place)
  | setDiscriminant (p : Place) (variant : Ix)
  | storageLive (loc : Ix)
  | storageDead (loc : Ix)
  | retag (kind : Fin 4) (p : Place)
  | placeMention (p : Place)
  | ascribeUserType (p : Place) (variance : Fin 4)
  | coverage
  | assume (o : Operand)
  | copyNonoverlapping (src dst count : Operand)
  | constEvalCounter
  | nop
  | backwardIncompatibleDropHint (p : Place) (reason : UInt8)

def StmtKind.enc : StmtKind → ByteArray
  | .assign p r => byteE 0 ++ Place.enc p ++ Rvalue.enc r
  | .fakeRead c p => byteE 1 ++ finE c ++ Place.enc p
  | .setDiscriminant p v => byteE 2 ++ Place.enc p ++ lebE v
  | .storageLive l => byteE 3 ++ lebE l
  | .storageDead l => byteE 4 ++ lebE l
  | .retag k p => byteE 5 ++ finE k ++ Place.enc p
  | .placeMention p => byteE 6 ++ Place.enc p
  | .ascribeUserType p v => byteE 7 ++ Place.enc p ++ finE v
  | .coverage => byteE 8
  | .assume o => byteE 9 ++ Operand.enc o
  | .copyNonoverlapping a b c => byteE 10 ++ Operand.enc a ++ Operand.enc b ++ Operand.enc c
  | .constEvalCounter => byteE 11
  | .nop => byteE 12
  | .backwardIncompatibleDropHint p r => byteE 13 ++ Place.enc p ++ byteE r

def StmtKind.dec : D StmtKind := do
  match (← byteD) with
  | 0 => do let p ← Place.dec; let r ← Rvalue.dec; pure (.assign p r)
  | 1 => do let c ← finD 5; let p ← Place.dec; pure (.fakeRead c p)
  | 2 => do let p ← Place.dec; let v ← lebD; pure (.setDiscriminant p v)
  | 3 => do let l ← lebD; pure (.storageLive l)
  | 4 => do let l ← lebD; pure (.storageDead l)
  | 5 => do let k ← finD 4; let p ← Place.dec; pure (.retag k p)
  | 6 => do let p ← Place.dec; pure (.placeMention p)
  | 7 => do let p ← Place.dec; let v ← finD 4; pure (.ascribeUserType p v)
  | 8 => pure .coverage
  | 9 => do let o ← Operand.dec; pure (.assume o)
  | 10 => do
    let a ← Operand.dec
    let b ← Operand.dec
    let c ← Operand.dec
    pure (.copyNonoverlapping a b c)
  | 11 => pure .constEvalCounter
  | 12 => pure .nop
  | 13 => do let p ← Place.dec; let r ← byteD; pure (.backwardIncompatibleDropHint p r)
  | t => badTag "statement" t

instance : Dc StmtKind.enc StmtKind.dec where law := by rt [StmtKind.enc, StmtKind.dec]

structure Stmt where
  span : Ix
  kind : StmtKind

def Stmt.enc (s : Stmt) : ByteArray := lebE s.span ++ StmtKind.enc s.kind

def Stmt.dec : D Stmt := do
  let span ← lebD
  let kind ← StmtKind.dec
  pure { span, kind }

instance : Dc Stmt.enc Stmt.dec where law := by rt [Stmt.enc, Stmt.dec]

/-- What a unwinding edge does (5.5). -/
inductive Unwind where
  | continue_
  | unreachable
  | terminate (reason : Fin 2)
  | cleanup (block : Ix)

def Unwind.enc : Unwind → ByteArray
  | .continue_ => byteE 0
  | .unreachable => byteE 1
  | .terminate r => byteE 2 ++ finE r
  | .cleanup b => byteE 3 ++ lebE b

def Unwind.dec : D Unwind := do
  match (← byteD) with
  | 0 => pure .continue_
  | 1 => pure .unreachable
  | 2 => do let r ← finD 2; pure (.terminate r)
  | 3 => do let b ← lebD; pure (.cleanup b)
  | t => badTag "unwind" t

instance : Dc Unwind.enc Unwind.dec where law := by rt [Unwind.enc, Unwind.dec]

/-- The message of an assert terminator (5.5). -/
inductive AssertMsg where
  | boundsCheck (len index : Operand)
  | overflow (op : Fin 8) (a b : Operand)
  | overflowNeg (o : Operand)
  | divisionByZero (o : Operand)
  | remainderByZero (o : Operand)
  | resumedAfterReturn
  | resumedAfterPanic
  | resumedAfterDrop
  | misalignedPointer (required found : Operand)
  | nullPointerDereference
  | invalidEnumConstruction (o : Operand)

def AssertMsg.enc : AssertMsg → ByteArray
  | .boundsCheck l i => byteE 0 ++ Operand.enc l ++ Operand.enc i
  | .overflow op a b => byteE 1 ++ finE op ++ Operand.enc a ++ Operand.enc b
  | .overflowNeg o => byteE 2 ++ Operand.enc o
  | .divisionByZero o => byteE 3 ++ Operand.enc o
  | .remainderByZero o => byteE 4 ++ Operand.enc o
  | .resumedAfterReturn => byteE 5
  | .resumedAfterPanic => byteE 6
  | .resumedAfterDrop => byteE 7
  | .misalignedPointer r f => byteE 8 ++ Operand.enc r ++ Operand.enc f
  | .nullPointerDereference => byteE 9
  | .invalidEnumConstruction o => byteE 10 ++ Operand.enc o

def AssertMsg.dec : D AssertMsg := do
  match (← byteD) with
  | 0 => do let l ← Operand.dec; let i ← Operand.dec; pure (.boundsCheck l i)
  | 1 => do
    let op ← finD 8
    let a ← Operand.dec
    let b ← Operand.dec
    pure (.overflow op a b)
  | 2 => do let o ← Operand.dec; pure (.overflowNeg o)
  | 3 => do let o ← Operand.dec; pure (.divisionByZero o)
  | 4 => do let o ← Operand.dec; pure (.remainderByZero o)
  | 5 => pure .resumedAfterReturn
  | 6 => pure .resumedAfterPanic
  | 7 => pure .resumedAfterDrop
  | 8 => do let r ← Operand.dec; let f ← Operand.dec; pure (.misalignedPointer r f)
  | 9 => pure .nullPointerDereference
  | 10 => do let o ← Operand.dec; pure (.invalidEnumConstruction o)
  | t => badTag "assert message" t

instance : Dc AssertMsg.enc AssertMsg.dec where law := by rt [AssertMsg.enc, AssertMsg.dec]

/-- The resolution of a call: rustc's answer to "which function does this call reach" (5.5). -/
inductive Resolution where
  | unknown
  | item (d : Ix) (args : List GArg)
  | virtual_ (d : Ix) (slot : Nat) (args : List GArg)
  | generic (d : Ix) (args : List GArg)
  | intrinsic (d : Ix) (args : List GArg)
  | shim (shim : UInt8) (d : Ix) (args : List GArg)
  | fnPointer
  | closure

def Resolution.enc : Resolution → ByteArray
  | .unknown => byteE 0
  | .item d a => byteE 1 ++ lebE d ++ listE GArg.enc a
  | .virtual_ d s a => byteE 2 ++ lebE d ++ lebE s ++ listE GArg.enc a
  | .generic d a => byteE 3 ++ lebE d ++ listE GArg.enc a
  | .intrinsic d a => byteE 4 ++ lebE d ++ listE GArg.enc a
  | .shim k d a => byteE 5 ++ byteE k ++ lebE d ++ listE GArg.enc a
  | .fnPointer => byteE 6
  | .closure => byteE 7

def Resolution.dec : D Resolution := do
  match (← byteD) with
  | 0 => pure .unknown
  | 1 => do let d ← lebD; let a ← listD GArg.dec; pure (.item d a)
  | 2 => do let d ← lebD; let s ← lebD; let a ← listD GArg.dec; pure (.virtual_ d s a)
  | 3 => do let d ← lebD; let a ← listD GArg.dec; pure (.generic d a)
  | 4 => do let d ← lebD; let a ← listD GArg.dec; pure (.intrinsic d a)
  | 5 => do let k ← byteD; let d ← lebD; let a ← listD GArg.dec; pure (.shim k d a)
  | 6 => pure .fnPointer
  | 7 => pure .closure
  | t => badTag "call resolution" t

instance : Dc Resolution.enc Resolution.dec where law := by rt [Resolution.enc, Resolution.dec]

/-- A terminator's kind (5.5); every terminator also has a span. -/
inductive TermKind where
  | goto (b : Ix)
  | switchInt (discr : Operand) (targets : List (Nat × Ix)) (otherwise : Ix)
  | unwindResume
  | unwindTerminate (reason : Fin 2)
  | return_
  | unreachable
  | drop (p : Place) (target : Ix) (unwind : Unwind) (replace : Bool)
  | call (func : Operand) (args : List Operand) (dest : Place) (target : Option Ix) (unwind : Unwind)
      (source : Fin 5) (res : Resolution)
  | tailCall (func : Operand) (args : List Operand) (res : Resolution)
  | assert (cond : Operand) (expected : Bool) (msg : AssertMsg) (target : Ix) (unwind : Unwind)
  | yield
  | coroutineDrop
  | falseEdge (real imaginary : Ix)
  | falseUnwind (real : Ix) (unwind : Unwind)
  | inlineAsm (operands : Nat) (targets : List Ix) (unwind : Unwind)

def TermKind.enc : TermKind → ByteArray
  | .goto b => byteE 0 ++ lebE b
  | .switchInt o ts ow => byteE 1 ++ Operand.enc o ++ listE (pairE lebE lebE) ts ++ lebE ow
  | .unwindResume => byteE 2
  | .unwindTerminate r => byteE 3 ++ finE r
  | .return_ => byteE 4
  | .unreachable => byteE 5
  | .drop p t u r => byteE 6 ++ Place.enc p ++ lebE t ++ Unwind.enc u ++ boolE r
  | .call f a d t u s r =>
    byteE 7 ++ Operand.enc f ++ listE Operand.enc a ++ Place.enc d ++ optE lebE t ++ Unwind.enc u ++
      finE s ++ Resolution.enc r
  | .tailCall f a r => byteE 8 ++ Operand.enc f ++ listE Operand.enc a ++ Resolution.enc r
  | .assert c e m t u => byteE 9 ++ Operand.enc c ++ boolE e ++ AssertMsg.enc m ++ lebE t ++ Unwind.enc u
  | .yield => byteE 10
  | .coroutineDrop => byteE 11
  | .falseEdge a b => byteE 12 ++ lebE a ++ lebE b
  | .falseUnwind a u => byteE 13 ++ lebE a ++ Unwind.enc u
  | .inlineAsm n ts u => byteE 14 ++ lebE n ++ listE lebE ts ++ Unwind.enc u

def TermKind.dec : D TermKind := do
  match (← byteD) with
  | 0 => do let b ← lebD; pure (.goto b)
  | 1 => do
    let o ← Operand.dec
    let ts ← listD (pairD lebD lebD)
    let ow ← lebD
    pure (.switchInt o ts ow)
  | 2 => pure .unwindResume
  | 3 => do let r ← finD 2; pure (.unwindTerminate r)
  | 4 => pure .return_
  | 5 => pure .unreachable
  | 6 => do
    let p ← Place.dec
    let t ← lebD
    let u ← Unwind.dec
    let r ← boolD
    pure (.drop p t u r)
  | 7 => do
    let f ← Operand.dec
    let a ← listD Operand.dec
    let d ← Place.dec
    let t ← optD lebD
    let u ← Unwind.dec
    let s ← finD 5
    let r ← Resolution.dec
    pure (.call f a d t u s r)
  | 8 => do
    let f ← Operand.dec
    let a ← listD Operand.dec
    let r ← Resolution.dec
    pure (.tailCall f a r)
  | 9 => do
    let c ← Operand.dec
    let e ← boolD
    let m ← AssertMsg.dec
    let t ← lebD
    let u ← Unwind.dec
    pure (.assert c e m t u)
  | 10 => pure .yield
  | 11 => pure .coroutineDrop
  | 12 => do let a ← lebD; let b ← lebD; pure (.falseEdge a b)
  | 13 => do let a ← lebD; let u ← Unwind.dec; pure (.falseUnwind a u)
  | 14 => do let n ← lebD; let ts ← listD lebD; let u ← Unwind.dec; pure (.inlineAsm n ts u)
  | t => badTag "terminator" t

instance : Dc TermKind.enc TermKind.dec where law := by rt [TermKind.enc, TermKind.dec]

structure Terminator where
  span : Ix
  kind : TermKind

def Terminator.enc (t : Terminator) : ByteArray := lebE t.span ++ TermKind.enc t.kind

def Terminator.dec : D Terminator := do
  let span ← lebD
  let kind ← TermKind.dec
  pure { span, kind }

instance : Dc Terminator.enc Terminator.dec where law := by rt [Terminator.enc, Terminator.dec]

structure Block where
  cleanup : Bool
  stmts : List Stmt
  term : Terminator

def Block.enc (b : Block) : ByteArray := boolE b.cleanup ++ listE Stmt.enc b.stmts ++ Terminator.enc b.term

def Block.dec : D Block := do
  let cleanup ← boolD
  let stmts ← listD Stmt.dec
  let term ← Terminator.dec
  pure { cleanup, stmts, term }

instance : Dc Block.enc Block.dec where law := by rt [Block.enc, Block.dec]

/-- A function's signature: unsafe, C-variadic, ABI (string), the input and output types, and (version 3, `FORMAT.md`
3.8) the region ids of the slots of each of those types. -/
structure Sig where
  unsafe_ : Bool
  variadic : Bool
  abi : Ix
  tys : List Ix
  regions : List (List Nat)

def Sig.enc (s : Sig) : ByteArray :=
  boolE s.unsafe_ ++ boolE s.variadic ++ lebE s.abi ++ listE lebE s.tys ++ listE (listE lebE) s.regions

def Sig.dec : D Sig := do
  let unsafe_ ← boolD
  let variadic ← boolD
  let abi ← lebD
  let tys ← listD lebD
  let regions ← listD (listD lebD)
  pure { unsafe_, variadic, abi, tys, regions }

instance : Dc Sig.enc Sig.dec where law := by rt [Sig.enc, Sig.dec]

structure Local where
  ty : Ix
  mutable : Bool
  span : Ix

def Local.enc (l : Local) : ByteArray := lebE l.ty ++ boolE l.mutable ++ lebE l.span

def Local.dec : D Local := do
  let ty ← lebD
  let mutable ← boolD
  let span ← lebD
  pure { ty, mutable, span }

instance : Dc Local.enc Local.dec where law := by rt [Local.enc, Local.dec]

/-- What a debug-info entry names: a place, or a constant. -/
inductive DebugVal where
  | place (p : Place)
  | const

def DebugVal.enc : DebugVal → ByteArray
  | .place p => byteE 0 ++ Place.enc p
  | .const => byteE 1

def DebugVal.dec : D DebugVal := do
  match (← byteD) with
  | 0 => do let p ← Place.dec; pure (.place p)
  | 1 => pure .const
  | t => badTag "debug info" t

instance : Dc DebugVal.enc DebugVal.dec where law := by rt [DebugVal.enc, DebugVal.dec]

structure DebugInfo where
  name : Ix
  span : Ix
  val : DebugVal

def DebugInfo.enc (d : DebugInfo) : ByteArray := lebE d.name ++ lebE d.span ++ DebugVal.enc d.val

def DebugInfo.dec : D DebugInfo := do
  let name ← lebD
  let span ← lebD
  let val ← DebugVal.dec
  pure { name, span, val }

instance : Dc DebugInfo.enc DebugInfo.dec where law := by rt [DebugInfo.enc, DebugInfo.dec]

/-- A body record (section 5): MIR of one function, closure, const or static. -/
structure Body where
  def_ : Ix
  kind : Fin 32
  sig : Option Sig
  generics : Generics
  span : Ix
  argCount : Nat
  locals : List Local
  debug : List DebugInfo
  blocks : List Block

def Body.enc (b : Body) : ByteArray :=
  lebE b.def_ ++ finE b.kind ++ optE Sig.enc b.sig ++ Generics.enc b.generics ++ lebE b.span ++
    lebE b.argCount ++ listE Local.enc b.locals ++ listE DebugInfo.enc b.debug ++ listE Block.enc b.blocks

def Body.dec : D Body := do
  let def_ ← lebD
  let kind ← finD 32
  let sig ← optD Sig.dec
  let generics ← Generics.dec
  let span ← lebD
  let argCount ← lebD
  let locals ← listD Local.dec
  let debug ← listD DebugInfo.dec
  let blocks ← listD Block.dec
  pure { def_, kind, sig, generics, span, argCount, locals, debug, blocks }

instance : Dc Body.enc Body.dec where law := by rt [Body.enc, Body.dec]

/-- A promoted body record (section 5.6): the MIR of one promoted constant of `owner` (a def of the bodies table),
named by `index`, the `promoted` index a constant operand of kind unevaluated carries.  The local `0` is the value. -/
structure PromotedBody where
  owner : Ix
  index : Nat
  argCount : Nat
  locals : List Local
  debug : List DebugInfo
  blocks : List Block

def PromotedBody.enc (b : PromotedBody) : ByteArray :=
  lebE b.owner ++ lebE b.index ++ lebE b.argCount ++ listE Local.enc b.locals ++ listE DebugInfo.enc b.debug ++
    listE Block.enc b.blocks

def PromotedBody.dec : D PromotedBody := do
  let owner ← lebD
  let index ← lebD
  let argCount ← lebD
  let locals ← listD Local.dec
  let debug ← listD DebugInfo.dec
  let blocks ← listD Block.dec
  pure { owner, index, argCount, locals, debug, blocks }

instance : Dc PromotedBody.enc PromotedBody.dec where law := by rt [PromotedBody.enc, PromotedBody.dec]

/-- A callee record (section 5.7): a def called or referenced as a fn item that has no body record in the file
(standard-library items, trait methods, other crates' functions), with its signature and its flattened generics:
`generics.preds` holds the predicates of the item and of every parent, parents first. -/
structure CalleeDef where
  def_ : Ix
  sig : Option Sig
  generics : Generics

def CalleeDef.enc (c : CalleeDef) : ByteArray := lebE c.def_ ++ optE Sig.enc c.sig ++ Generics.enc c.generics

def CalleeDef.dec : D CalleeDef := do
  let def_ ← lebD
  let sig ← optD Sig.dec
  let generics ← Generics.dec
  pure { def_, sig, generics }

instance : Dc CalleeDef.enc CalleeDef.dec where law := by rt [CalleeDef.enc, CalleeDef.dec]

/-- A monomorphised instance record (section 5.8, version 4): the MIR of a generic item (`def_`, a fn, assoc fn or
closure) with the instance's arguments `args` substituted and its projections normalised, as rustc instantiates it
for a concrete call site of the crate.  `sig` is the item's signature with the arguments substituted (closures have
none); the rest is as a body record. -/
structure InstanceBody where
  def_ : Ix
  args : List GArg
  sig : Option Sig
  span : Ix
  argCount : Nat
  locals : List Local
  debug : List DebugInfo
  blocks : List Block

def InstanceBody.enc (b : InstanceBody) : ByteArray :=
  lebE b.def_ ++ listE GArg.enc b.args ++ optE Sig.enc b.sig ++ lebE b.span ++ lebE b.argCount ++
    listE Local.enc b.locals ++ listE DebugInfo.enc b.debug ++ listE Block.enc b.blocks

def InstanceBody.dec : D InstanceBody := do
  let def_ ← lebD
  let args ← listD GArg.dec
  let sig ← optD Sig.dec
  let span ← lebD
  let argCount ← lebD
  let locals ← listD Local.dec
  let debug ← listD DebugInfo.dec
  let blocks ← listD Block.dec
  pure { def_, args, sig, span, argCount, locals, debug, blocks }

instance : Dc InstanceBody.enc InstanceBody.dec where law := by rt [InstanceBody.enc, InstanceBody.dec]

/-- An ADT projection record (`FORMAT.md` 5.9, version 5): the closed ADT type `ty` and the values of its declaration's
alias slots at its arguments. -/
structure AdtProj where
  ty : Ix
  slots : List Ix

def AdtProj.enc (r : AdtProj) : ByteArray := lebE r.ty ++ listE lebE r.slots

def AdtProj.dec : D AdtProj := do
  let ty ← lebD
  let slots ← listD lebD
  pure { ty, slots }

instance : Dc AdtProj.enc AdtProj.dec where law := by rt [AdtProj.enc, AdtProj.dec]

end RustMir
