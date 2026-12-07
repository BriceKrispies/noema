import Noema.Layer1.Model
/-!
# The layer-2 dialect contract (WG-6476)

Layer 2 of `docs/VISION.md` ("Three layers of representation") holds one language's own meaning after its front
end: Rust's borrow-checked MIR, nyn's NMIR, and the dialects to come.  Every dialect is a plugin; this module is the
one contract they all follow, so every language looks the same to tools.  Everything here is pure; the plugins hold
the I/O.

## Constructs and stable keys

A **construct** is the unit of a dialect: one value object per function, type, impl, trait or alias, of a type the
dialect declares.  Its object id is `<ConstructKind.idPrefix><key>`.  The **key** is a stable name the language gives
the construct (rustc's unique def path, nyn's `<program>:<symbol>`), never a table index and never a content hash, so
a change to one construct changes that construct's object and no other (`keyProblem` refuses the keys that are
positions).  A dialect names its construct kinds, the type each kind has (and, when several kinds share one type, the
constructor), and the **translation rules** it may cite when its constructs are translated to layer 3 (`Dialect`).

## Links, both directions, as objects of their own

The construct's own object is never rewritten by a link, so ingesting layer 1 again or translating to layer 3 later
changes only the link objects:

```
l2.Down  = Node (item : str) (how : int) (sl sc el ec : int)   -- a layer-1 node
         | Unlinked (reason : str)                              -- no layer-1 node, and why
l2.Link  = Link (dialect kind key : str) (down : l2.Downs)      -- l2.link:<dialect>:<key>, written at ingest
l2.Up    = Defined (def rule : str)                             -- a layer-3 definition and the rule that made it
         | Refused (rule reason : str)                          -- the rule did not cover it, and why
l2.Translation = Translation (dialect key : str) (ups : l2.Ups) -- l2.up:<dialect>:<key>, written by translation
```

* `item` is the object id of the layer-1 node: the `syn.Item` the construct comes from, or the `syn.File` when the
  construct sits outside any item.  `how` is `1` exact (the node starts where the construct's own definition
  does), `2` by name (a node of that name, at another position: the source moved since the export), `3` contained
  (the smallest node that holds the construct's span: a macro call, a closure, generated code).  `sl sc el ec` is the
  construct's span in the file as its front end reports it (lines and columns from 1; zero when it reports none).
* A construct with no layer-1 node has one `Unlinked` entry with a named reason; a construct with several nodes (an
  expansion) has one `Node` for each.  A construct is never left without a `Link`.
* `def` is the object id of the layer-3 definition.  A construct is translated into one or more, each naming the
  rule; a construct the rules do not cover is `Refused` with the rule's own refusal name.  A construct with no
  `l2.up` object is simply not translated yet (reported as coverage, not as an error).
* The other direction of the layer-1 link (a layer-1 node to the constructs it produces) is derived from the `Link`
  objects (`constructsAt`), never stored.

The audit checks every `Dialect` a plugin declares (`Dialect.check`, `checkAll`), and the plugins' check commands run
`conformance` over their stored objects.
-/
namespace Noema.Layer2
open Noema Noema.Layer1

def tDown : TypeId := "l2.Down"
def tDowns : TypeId := "l2.Downs"
def tLink : TypeId := "l2.Link"
def tUp : TypeId := "l2.Up"
def tUps : TypeId := "l2.Ups"
def tTranslation : TypeId := "l2.Translation"

def downsTy : Ty := .adt tDowns []
def upsTy : Ty := .adt tUps []

/-- The type declarations, with their object ids (a type's object id is its type id). -/
def typeObjects : List (ObjId × SemObject) :=
  [(tDown, .type ⟨0, [⟨"Node", [.str, .int, .int, .int, .int, .int]⟩, ⟨"Unlinked", [.str]⟩]⟩),
   (tDowns, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [.adt tDown [], downsTy]⟩]⟩),
   (tLink, .type ⟨0, [⟨"Link", [.str, .str, .str, downsTy]⟩]⟩),
   (tUp, .type ⟨0, [⟨"Defined", [.str, .str]⟩, ⟨"Refused", [.str, .str]⟩]⟩),
   (tUps, .type ⟨0, [⟨"Nil", []⟩, ⟨"Cons", [.adt tUp [], upsTy]⟩]⟩),
   (tTranslation, .type ⟨0, [⟨"Translation", [.str, .str, upsTy]⟩]⟩)]

/-! ## The dialect declaration -/

/-- One kind of construct: its name, the type of its objects, the prefix of their ids and, when several kinds share
a type and a prefix, the constructor that picks this kind. -/
structure ConstructKind where
  name : String
  typeId : TypeId
  idPrefix : String
  ctor : Option Nat := none
  deriving Repr, Inhabited, BEq

/-- A dialect: what a plugin declares once, so the audit and the tools can check it.  `grammar` is the layer-1 grammar
its constructs link down to (the `syn.File` grammar tag); `rules` are the translation-rule ids its layer-3
translation may cite, each `<name>.<rule>`; `keys` says in one line how a key is made. -/
structure Dialect where
  name : String
  grammar : String
  kinds : List ConstructKind
  rules : List String
  keys : String
  deriving Repr, BEq

def linkPrefix (dialect : String) : String := "l2.link:" ++ dialect ++ ":"
def upPrefix (dialect : String) : String := "l2.up:" ++ dialect ++ ":"
def linkId (dialect key : String) : ObjId := linkPrefix dialect ++ key
def upId (dialect key : String) : ObjId := upPrefix dialect ++ key

/-- Id prefixes the contract and layer 1 own: no dialect's constructs may live under them. -/
def reservedPrefixes : List String := ["l2.", "syn."]

def nameChar (c : Char) : Bool := c.isLower || c.isDigit || c == '-'

/-- Why a key is not a stable name, if it is not: empty, padded, containing a control character, or only digits
(a table index). -/
def keyProblem (key : String) : Option String :=
  if key.isEmpty then some "empty key"
  else if key.any (fun c => c.toNat < 32 || c.toNat == 127) then some "key holds a control character"
  else if key != key.trimAscii.toString then some "key has leading or trailing space"
  else if key.all Char.isDigit then some "key is a number (a position, not a name)"
  else none

/-- The problems of one dialect's declaration; empty when it is well formed. -/
def Dialect.check (d : Dialect) : List String := Id.run do
  let mut ps : List String := []
  let p (s : String) : List String → List String := (s :: ·)
  if d.name.isEmpty || !d.name.all nameChar then ps := p s!"dialect name `{d.name}` is not lower-case letters, digits and `-`" ps
  if d.grammar.isEmpty then ps := p s!"{d.name}: no layer-1 grammar" ps
  if d.kinds.isEmpty then ps := p s!"{d.name}: no construct kinds" ps
  if d.keys.isEmpty then ps := p s!"{d.name}: the key scheme is not described" ps
  for (k, i) in d.kinds.zipIdx do
    if k.name.isEmpty then ps := p s!"{d.name}: construct kind {i} has no name" ps
    if k.typeId.isEmpty then ps := p s!"{d.name}.{k.name}: no object type" ps
    if k.idPrefix.isEmpty || !k.idPrefix.endsWith ":" then
      ps := p s!"{d.name}.{k.name}: id prefix `{k.idPrefix}` must be non-empty and end with `:`" ps
    if reservedPrefixes.any (fun r => k.idPrefix.startsWith r) then
      ps := p s!"{d.name}.{k.name}: id prefix `{k.idPrefix}` is reserved (layer 1 and the contract own `l2.` and `syn.`)" ps
    for (m, j) in d.kinds.zipIdx do
      if m.name == k.name && j < i then ps := p s!"{d.name}: construct kind `{k.name}` declared twice" ps
      if j < i && m.idPrefix == k.idPrefix && (m.ctor.isNone || m.ctor == k.ctor) then
        ps := p s!"{d.name}: kinds `{m.name}` and `{k.name}` share prefix `{k.idPrefix}` without different constructors" ps
      if j != i && m.idPrefix != k.idPrefix && (k.idPrefix.startsWith m.idPrefix) then
        ps := p s!"{d.name}: prefix `{k.idPrefix}` of `{k.name}` lies under `{m.idPrefix}` of `{m.name}`" ps
  for (r, i) in d.rules.zipIdx do
    if !r.startsWith (d.name ++ ".") || r.length ≤ d.name.length + 1 then
      ps := p s!"{d.name}: rule id `{r}` must be `{d.name}.<rule>`" ps
    if (d.rules.take i).contains r then ps := p s!"{d.name}: rule id `{r}` declared twice" ps
  return ps.reverse

/-- The problems of a set of dialects: each well formed, names distinct, and no id prefix of one under another's. -/
def checkAll (ds : List Dialect) : List String := Id.run do
  let mut ps : List String := ds.flatMap Dialect.check
  for (d, i) in ds.zipIdx do
    for (e, j) in ds.zipIdx do
      if j < i && d.name == e.name then ps := ps ++ [s!"dialect `{d.name}` declared twice"]
      if j != i then
        for k in d.kinds do
          for m in e.kinds do
            if k.idPrefix.startsWith m.idPrefix || m.idPrefix.startsWith k.idPrefix then
              if j < i then
                ps := ps ++ [s!"{d.name}.{k.name} and {e.name}.{m.name}: id prefixes `{k.idPrefix}` and `{m.idPrefix}` overlap"]
  return ps

/-! ## Values -/

/-- A link down to layer 1. -/
inductive Down where
  | node (item : String) (how : Nat) (sl sc el ec : Nat)
  | unlinked (reason : String)
  deriving Repr, Inhabited, BEq

def Down.toD : Down → DataVal
  | .node item how sl sc el ec => .con tDown 0 [strD item, natD how, natD sl, natD sc, natD el, natD ec]
  | .unlinked r => .con tDown 1 [strD r]

def Down.ofD : DataVal → Option Down
  | .con t 0 [i, h, a, b, c, e] =>
    if t != tDown then none else do
      some (.node (← strOf? i) (← natOf? h) (← natOf? a) (← natOf? b) (← natOf? c) (← natOf? e))
  | .con t 1 [r] => if t != tDown then none else do some (.unlinked (← strOf? r))
  | _ => none

/-- A link up to layer 3: a definition and the rule that made it, or the rule's refusal. -/
inductive Up where
  | defined (def_ rule : String)
  | refused (rule reason : String)
  deriving Repr, Inhabited, BEq

def Up.toD : Up → DataVal
  | .defined d r => .con tUp 0 [strD d, strD r]
  | .refused r why => .con tUp 1 [strD r, strD why]

def Up.ofD : DataVal → Option Up
  | .con t 0 [d, r] => if t != tUp then none else do some (.defined (← strOf? d) (← strOf? r))
  | .con t 1 [r, w] => if t != tUp then none else do some (.refused (← strOf? r) (← strOf? w))
  | _ => none

def downsD (xs : List Down) : DataVal :=
  xs.foldr (fun x acc => .con tDowns 1 [x.toD, acc]) (.con tDowns 0 [])

def upsD (xs : List Up) : DataVal :=
  xs.foldr (fun x acc => .con tUps 1 [x.toD, acc]) (.con tUps 0 [])

/-- The elements of a chain of `cons` cells of type `t`, in order. -/
def chainOf (t : TypeId) : Nat → DataVal → List DataVal → Option (List DataVal)
  | 0, _, _ => none
  | _ + 1, .con t' 0 [], acc => if t' == t then some acc.reverse else none
  | f + 1, .con t' 1 [h, tl], acc => if t' == t then chainOf t f tl (h :: acc) else none
  | _, _, _ => none

/-- The `l2.link` value of a construct. -/
structure Link where
  dialect : String
  kind : String
  key : String
  down : List Down
  deriving Repr, Inhabited, BEq

def Link.toD (l : Link) : DataVal := .con tLink 0 [strD l.dialect, strD l.kind, strD l.key, downsD l.down]

def Link.ofD (d : DataVal) : Option Link :=
  match d with
  | .con t 0 [a, b, c, ds] =>
    if t != tLink then none else do
      let cells ← chainOf tDowns (d.size + 1) ds []
      some ⟨← strOf? a, ← strOf? b, ← strOf? c, ← cells.mapM Down.ofD⟩
  | _ => none

/-- The `l2.up` value of a construct. -/
structure Translation where
  dialect : String
  key : String
  ups : List Up
  deriving Repr, Inhabited, BEq

def Translation.toD (t : Translation) : DataVal := .con tTranslation 0 [strD t.dialect, strD t.key, upsD t.ups]

def Translation.ofD (d : DataVal) : Option Translation :=
  match d with
  | .con t 0 [a, b, us] =>
    if t != tTranslation then none else do
      let cells ← chainOf tUps (d.size + 1) us []
      some ⟨← strOf? a, ← strOf? b, ← cells.mapM Up.ofD⟩
  | _ => none

/-- The link objects of a construct: `(l2.link id, value)`. -/
def Link.object (l : Link) : ObjId × SemObject := (linkId l.dialect l.key, .value ⟨.adt tLink [], l.toD⟩)

def Translation.object (t : Translation) : ObjId × SemObject :=
  (upId t.dialect t.key, .value ⟨.adt tTranslation [], t.toD⟩)

/-! ## Reading a construct -/

/-- The kind and key of an object, when its id and value say it is a construct of `d`: the id lies under the kind's
prefix, the value is of the kind's type and, when the kind names one, its constructor.  A value of the same prefix
that is not a construct (a stub, a callee record) is `none`. -/
def Dialect.construct? (d : Dialect) (id : ObjId) (v : DataVal) : Option (ConstructKind × String) :=
  d.kinds.findSome? fun k =>
    if !id.startsWith k.idPrefix then none
    else match v with
      | .con t c _ =>
        if t == k.typeId && (k.ctor.isNone || k.ctor == some c) then some (k, (id.drop k.idPrefix.length).toString)
        else none
      | _ => none

/-- Conformance of one construct to the contract, given the store as `fetch` (every object's value by id).
Problems found:
* the key is not a stable name;
* no `l2.link` object, or one that does not decode, or whose dialect, kind or key differ from the construct's, or
  with no entry at all;
* a `Node` whose layer-1 item does not exist, or whose `how` is not `1`, `2` or `3`;
* an `l2.up` object that does not decode or names another dialect or key, a `Defined` whose definition does not
  exist, or a rule that is not one of the dialect's. -/
def conformsOne (d : Dialect) (fetch : ObjId → Option DataVal) (id : ObjId) (v : DataVal) : List String := Id.run do
  match d.construct? id v with
  | none => return []
  | some (k, key) =>
    let mut ps : List String := []
    let at_ (s : String) : String := s!"{id}: {s}"
    if let some e := keyProblem key then ps := ps ++ [at_ e]
    match fetch (linkId d.name key) with
    | none => ps := ps ++ [at_ "no l2.link object"]
    | some lv =>
      match Link.ofD lv with
      | none => ps := ps ++ [at_ "the l2.link object does not decode"]
      | some l =>
        if l.dialect != d.name || l.kind != k.name || l.key != key then
          ps := ps ++ [at_ s!"the l2.link names {l.dialect}/{l.kind}/{l.key}"]
        if l.down.isEmpty then ps := ps ++ [at_ "the l2.link has no entry (a construct without a layer-1 node says why)"]
        for dn in l.down do
          match dn with
          | .node item how _ _ _ _ =>
            if (fetch item).isNone then ps := ps ++ [at_ s!"links down to {item}, which does not exist"]
            if how < 1 || how > 3 then ps := ps ++ [at_ s!"link kind {how} is not 1, 2 or 3"]
          | .unlinked r => if r.isEmpty then ps := ps ++ [at_ "an unlinked entry names no reason"]
    match fetch (upId d.name key) with
    | none => pure ()
    | some uv =>
      match Translation.ofD uv with
      | none => ps := ps ++ [at_ "the l2.up object does not decode"]
      | some t =>
        if t.dialect != d.name || t.key != key then ps := ps ++ [at_ s!"the l2.up names {t.dialect}/{t.key}"]
        if t.ups.isEmpty then ps := ps ++ [at_ "the l2.up has no entry"]
        for u in t.ups do
          match u with
          | .defined def_ rule =>
            if (fetch def_).isNone then ps := ps ++ [at_ s!"translated to {def_}, which does not exist"]
            if !d.rules.contains rule then ps := ps ++ [at_ s!"rule `{rule}` is not one of {d.name}'s"]
          | .refused rule why =>
            if !d.rules.contains rule then ps := ps ++ [at_ s!"rule `{rule}` is not one of {d.name}'s"]
            if why.isEmpty then ps := ps ++ [at_ "a refusal names no reason"]
    return ps

/-- Counts of what a dialect's constructs hold, for a report. -/
structure Coverage where
  constructs : Nat := 0
  linked : Nat := 0
  unlinked : Nat := 0
  translated : Nat := 0
  refused : Nat := 0
  deriving Repr, Inhabited

/-- Where one construct stands: linked down (has a `Node`) or only `Unlinked`, translated or refused or not yet. -/
def Coverage.add (c : Coverage) (d : Dialect) (fetch : ObjId → Option DataVal) (id : ObjId) (v : DataVal) : Coverage :=
  match d.construct? id v with
  | none => c
  | some (_, key) =>
    let l := (fetch (linkId d.name key)).bind Link.ofD
    let hasNode := (l.map fun l => l.down.any fun x => match x with | .node .. => true | _ => false).getD false
    let t := (fetch (upId d.name key)).bind Translation.ofD
    let isDef := (t.map fun t => t.ups.any fun x => match x with | .defined .. => true | _ => false).getD false
    let isRef := (t.map fun t => t.ups.any fun x => match x with | .refused .. => true | _ => false).getD false
    { constructs := c.constructs + 1,
      linked := c.linked + (if hasNode then 1 else 0),
      unlinked := c.unlinked + (if hasNode then 0 else 1),
      translated := c.translated + (if isDef then 1 else 0),
      refused := c.refused + (if isRef && !isDef then 1 else 0) }

/-- The constructs whose `Link` has a node at `item` (the layer-1 node to layer-2 direction), by key. -/
def constructsAt (links : List Link) (item : String) : List (String × String) :=
  links.filterMap fun l =>
    if l.down.any (fun x => match x with | .node i .. => i == item | _ => false) then some (l.kind, l.key) else none

end Noema.Layer2
