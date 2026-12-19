import Codegen.Code
import Noema.Graph.Hash
import Std.Data.HashMap
/-!
# `Codegen.Partition`: a module as a graph of compilation units (WG-6776)

`docs/design/rust-crate-graph.md` is the design note.  A target that compiles one unit at a time (rustc a crate, gcc a
translation unit) holds the whole unit at once, so one unit for a whole program makes the compiler's peak memory grow
with the program and every change recompile all of it.  This module cuts a `Codegen.Module` into units along the
program's own structure; it is target-neutral (it reads the code model and a place per declaration), and a target's
printer turns each unit into its files.

**Input.**  Per declaration: its name, its `Place` (with the root, fixed in a namespace, or free), its weight (the
length of its printed text, so the bound is the quantity the compiler's memory follows) and the names it refers to
(`declRefs`, read from the code model: calls, function references, closures' functions and every record or sum type
named in a type).

**Steps.**

1. condense the strongly connected components of the declaration graph (a component is never split: crates cannot
   depend on each other in a cycle); a component is fixed when one of its members is, in the least such namespace;
2. group the fixed components by namespace, top down: the shortest prefix of a component's namespace whose whole
   subtree weighs at most the bound is its group, else its own namespace;
3. condense cycles between groups (merged under the least group's name and `_cyc`), and rank the groups callees
   first;
4. place each free component, callees first, in the highest-ranked group it depends on, or, when it depends on no
   group, in the group of its home namespace (a new group when there is none);
5. condense cycles again, then cut every group above the bound, along its components in callee-first order, into
   chunks of at most the bound (a chunk depends only on earlier chunks, so no cycle appears);
6. the root's declarations are one more unit that depends on every other.

Every choice is made over sorted data, so the same module gives the same units.  Written as total Lean: the graph
walks run on fuel that counts their steps.
-/
namespace Codegen.Partition

open Codegen

/-- Where a declaration belongs: with the root (a program's exports and entry), fixed in the namespace `home` (a
definition or type with no type arguments), or free (an instance at type arguments, a `show` function), placed by the
partition with what it depends on; `home` is then the namespace of the definition or type it is an instance of. -/
structure Place where
  root : Bool := false
  fixed : Bool := true
  home : String := ""
  deriving Inhabited, BEq, Repr

/-! ## 1. What a declaration refers to -/

mutual
def tyRefs : Ty → List String
  | .agg n => [n]
  | .sum n => [n]
  | .fn ps r => tysRefs ps ++ tyRefs r
  | .clo ps r => tysRefs ps ++ tyRefs r
  | .array t => tyRefs t
  | .sint _ => [] | .uint _ => [] | .float _ => [] | .ptr => [] | .void => [] | .str => [] | .big => []
def tysRefs : List Ty → List String
  | [] => []
  | t :: ts => tyRefs t ++ tysRefs ts
end

mutual
def exRefs : Ex → List String
  | .var _ => []
  | .int t _ => tyRefs t
  | .floatBits _ _ => []
  | .bin _ t a b => tyRefs t ++ exRefs a ++ exRefs b
  | .cmp _ t a b => tyRefs t ++ exRefs a ++ exRefs b
  | .bnot t a => tyRefs t ++ exRefs a
  | .conv t u a => tyRefs t ++ tyRefs u ++ exRefs a
  | .bitcast t u a => tyRefs t ++ tyRefs u ++ exRefs a
  | .sat t u a => tyRefs t ++ tyRefs u ++ exRefs a
  | .sqrt t a => tyRefs t ++ exRefs a
  | .load t a => tyRefs t ++ exRefs a
  | .offset a b => exRefs a ++ exRefs b
  | .addr n => [n]
  | .call f args => f :: exsRefs args
  | .select c a b => exRefs c ++ exRefs a ++ exRefs b
  | .funcRef f => [f]
  | .callInd t f args => tyRefs t ++ exRefs f ++ exsRefs args
  | .mkAgg n fs => n :: exsRefs fs
  | .field e _ => exRefs e
  | .mkSum n _ fs => n :: exsRefs fs
  | .mkArr t es => tyRefs t ++ exsRefs es
  | .arrLen a => exRefs a
  | .arrGet t a i => tyRefs t ++ exRefs a ++ exRefs i
  | .arrSet t a i v => tyRefs t ++ exRefs a ++ exRefs i ++ exRefs v
  | .arrPush t a v => tyRefs t ++ exRefs a ++ exRefs v
  | .arrMake t n v => tyRefs t ++ exRefs n ++ exRefs v
  | .arrSlice t a o n => tyRefs t ++ exRefs a ++ exRefs o ++ exRefs n
  | .arrConcat t a b => tyRefs t ++ exRefs a ++ exRefs b
  | .strLit _ => []
  | .strOp _ args => exsRefs args
  | .bigOp _ args => exsRefs args
  | .recUpd n b fs => n :: exRefs b ++ fieldsRefs fs
  | .mkClo t f caps => f :: tyRefs t ++ exsRefs caps
  | .callClo t f args => tyRefs t ++ exRefs f ++ exsRefs args
def exsRefs : List Ex → List String
  | [] => []
  | e :: es => exRefs e ++ exsRefs es
def fieldsRefs : List (String × Ex) → List String
  | [] => []
  | (_, e) :: fs => exRefs e ++ fieldsRefs fs
end

mutual
def stRefs : St → List String
  | .set _ e => exRefs e
  | .store t a b => tyRefs t ++ exRefs a ++ exRefs b
  | .eval e => exRefs e
  | .copyBytes a b _ => exRefs a ++ exRefs b
  | .zeroBytes a _ => exRefs a
  | .trap c e => exRefs c ++ exRefs e
  | .goto _ => []
  | .branch c _ _ => exRefs c
  | .switch t e _ _ => tyRefs t ++ exRefs e
  | .ret e => exRefs e
  | .retVoid => []
  | .unreachable => []
  | .ite c a b => exRefs c ++ stsRefs a ++ stsRefs b
  | .sw t e arms d => tyRefs t ++ exRefs e ++ swRefs arms ++ stsRefs d
  | .loop _ b => stsRefs b
  | .brk _ => []
  | .cont _ => []
  | .cases n e arms d => n :: exRefs e ++ caseRefs arms ++ stsRefs d
  | .fail e => exRefs e
def stsRefs : List St → List String
  | [] => []
  | s :: ss => stRefs s ++ stsRefs ss
def swRefs : List (Nat × List St) → List String
  | [] => []
  | (_, b) :: as => stsRefs b ++ swRefs as
def caseRefs : List (String × List String × List St) → List String
  | [] => []
  | (_, _, b) :: as => stsRefs b ++ caseRefs as
end

def varsRefs : List Var → List String
  | [] => []
  | .mk _ t :: vs => tyRefs t ++ varsRefs vs

def blocksRefs : List Block → List String
  | [] => []
  | .mk _ b :: bs => stsRefs b ++ blocksRefs bs

/-- The module-level name a declaration introduces (`""` for a note). -/
def declName : Decl → String
  | .func (.mk n _ _ _ _ _ _ _) => n
  | .externFunc n _ _ _ => n
  | .externData n _ => n
  | .data n _ _ _ _ => n
  | .note _ => ""
  | .aggregate n _ => n
  | .sum n _ => n

/-- Every module-level name a declaration refers to (with repeats). -/
def declRefs : Decl → List String
  | .func (.mk _ _ r ps ls _ _ bs) => tyRefs r ++ varsRefs ps ++ varsRefs ls ++ blocksRefs bs
  | .externFunc _ _ r ps => tyRefs r ++ tysRefs ps
  | .externData _ _ => []
  | .data _ _ _ _ _ => []
  | .note _ => []
  | .aggregate _ fs => tysRefs (fs.map (·.2))
  | .sum _ cs => tysRefs (cs.flatMap (·.2))

/-! ## 2. Strongly connected components -/

/-- The strongly connected components of the graph on `0 .. n-1` with edges `adj` (an edge `v → w`: `v` depends on
`w`), each sorted, callees first: a component comes after every component it reaches (Tarjan's algorithm, run with an
explicit stack, roots and edges in index order). -/
def sccs (n : Nat) (adj : Array (Array Nat)) : Array (Array Nat) := Id.run do
  let fuel := adj.foldl (fun a es => a + es.size) 0 + n + 1
  let mut index : Array Nat := Array.replicate n 0
  let mut low : Array Nat := Array.replicate n 0
  let mut onStack : Array Bool := Array.replicate n false
  let mut stack : Array Nat := #[]
  let mut out : Array (Array Nat) := #[]
  let mut counter := 1
  for root in List.range n do
    if index.getD root 0 != 0 then continue
    index := index.setIfInBounds root counter
    low := low.setIfInBounds root counter
    counter := counter + 1
    stack := stack.push root
    onStack := onStack.setIfInBounds root true
    let mut cs : Array (Nat × Nat) := #[(root, 0)]
    for _ in List.range fuel do
      match cs.back? with
      | none => break
      | some (v, k) =>
        let es := adj.getD v #[]
        match es[k]? with
        | some w =>
          cs := cs.pop.push (v, k + 1)
          if index.getD w 0 == 0 then
            index := index.setIfInBounds w counter
            low := low.setIfInBounds w counter
            counter := counter + 1
            stack := stack.push w
            onStack := onStack.setIfInBounds w true
            cs := cs.push (w, 0)
          else if onStack.getD w false then
            low := low.setIfInBounds v (Nat.min (low.getD v 0) (index.getD w 0))
        | none =>
          cs := cs.pop
          if low.getD v 0 == index.getD v 0 then
            let mut comp : Array Nat := #[]
            for _ in List.range (stack.size + 1) do
              match stack.back? with
              | none => break
              | some x =>
                stack := stack.pop
                onStack := onStack.setIfInBounds x false
                comp := comp.push x
                if x == v then break
            out := out.push (comp.qsort (· < ·))
          match cs.back? with
          | some (u, _) => low := low.setIfInBounds u (Nat.min (low.getD u 0) (low.getD v 0))
          | none => pure ()
  out

/-! ## 3. The partition -/

/-- One declaration as the partition sees it. -/
structure Item where
  name : String
  place : Place
  weight : Nat
  refs : List String

/-- One unit of the result: its name (without the target's prefix), its declarations (sorted), the units it depends
on, directly or not (sorted), its weight and the namespaces it holds (sorted). -/
structure Part where
  name : String
  members : List String
  deps : List String
  weight : Nat
  namespaces : List String
  deriving Inhabited

structure Result where
  /-- every unit but the root, sorted by name -/
  units : List Part
  /-- the root: the declarations placed with the root; it depends on every unit -/
  root : Part

def sortStrs (xs : List String) : List String := (xs.toArray.qsort (· < ·)).toList

def dedupSorted : List String → List String
  | [] => []
  | [x] => [x]
  | x :: y :: r => if x == y then dedupSorted (y :: r) else x :: dedupSorted (y :: r)

def uniq (xs : List String) : List String := dedupSorted (sortStrs xs)

/-- The prefixes of a namespace, shortest first (`a.b.c` → `a`, `a.b`, `a.b.c`; `""` → `""`). -/
def prefixes (ns : String) : List String :=
  if ns.isEmpty then [""] else
  let segs := ns.splitOn "."
  (List.range segs.length).map fun i => ".".intercalate (segs.take (i + 1))

/-- A unit name made of a group's name: dots as `_`, other characters that are not alphanumeric as `_`, `top` for the
namespace with no name; a name longer than 48 characters is cut to 39 and given `_` and 8 hex digits of its hash. -/
def unitName (g : String) : String :=
  let base := if g.isEmpty then "top" else String.ofList (g.toList.map fun c => if c.isAlphanum then c else '_')
  if base.length ≤ 48 then base
  else String.ofList (base.toList.take 39) ++ "_" ++ String.ofList ((Noema.Hash.sha256HexBA g.toUTF8).toList.take 8)

/-- The partition of `items` into units of at most `bound` weight (a single component above the bound is a unit on
its own).  `reserved` are unit names a target uses itself (`rt`, `app`); a group whose name would be one of them is
given `_ns` after it. -/
def partition (items : Array Item) (bound : Nat) (reserved : List String := []) : Result := Id.run do
  let n := items.size
  let mut idx : Std.HashMap String Nat := {}
  for i in List.range n do
    idx := idx.insert (items.getD i ⟨"", {}, 0, []⟩).name i
  -- edges between declarations, each once, in index order
  let adj : Array (Array Nat) := items.mapIdx fun i it =>
    let ws := it.refs.filterMap fun r => match idx.get? r with
      | some w => if w == i then none else some w
      | none => none
    (ws.toArray.qsort (· < ·)).toList.eraseDups.toArray
  let comps := sccs n adj
  let nc := comps.size
  let mut compOf : Array Nat := Array.replicate n 0
  for c in List.range nc do
    for v in comps.getD c #[] do
      compOf := compOf.setIfInBounds v c
  let itemAt (v : Nat) : Item := items.getD v ⟨"", {}, 0, []⟩
  -- per component: root, fixed namespace, home, weight, dependencies (components)
  let compRoot : Array Bool := comps.map fun ms => ms.any fun v => (itemAt v).place.root
  let compFixed : Array (Option String) := comps.map fun ms =>
    let ks := ms.toList.filterMap fun v => let p := (itemAt v).place; if !p.root && p.fixed then some p.home else none
    (sortStrs ks).head?
  let compHome : Array String := comps.map fun ms => (sortStrs (ms.toList.map fun v => (itemAt v).place.home)).headD ""
  let compWeight : Array Nat := comps.map fun ms => ms.foldl (fun a v => a + (itemAt v).weight) 0
  let compDeps : Array (Array Nat) := comps.mapIdx fun c ms =>
    let ds := ms.toList.flatMap fun v => (adj.getD v #[]).toList.map fun w => compOf.getD w 0
    ((ds.filter (· != c)).toArray.qsort (· < ·)).toList.eraseDups.toArray
  -- step 2: namespace subtree weights of the fixed components, and each one's group
  let mut sub : Std.HashMap String Nat := {}
  for c in List.range nc do
    if compRoot.getD c false then continue
    match compFixed.getD c none with
    | none => pure ()
    | some h =>
      for p in prefixes h do
        sub := sub.insert p (sub.getD p 0 + compWeight.getD c 0)
  let groupOfNs (h : String) : String :=
    match (prefixes h).find? (fun p => sub.getD p 0 ≤ bound) with
    | some p => p
    | none => h
  -- groups by name; `grp` maps a component to its group's name ("" until placed; the root is not in a group)
  let mut grp : Array String := Array.replicate nc ""
  let mut placed : Array Bool := Array.replicate nc false
  for c in List.range nc do
    if compRoot.getD c false then continue
    match compFixed.getD c none with
    | some h =>
      grp := grp.setIfInBounds c (groupOfNs h)
      placed := placed.setIfInBounds c true
    | none => pure ()
  -- step 3: cycles between the fixed groups, and their ranks
  let condense (grp : Array String) (placed : Array Bool) : Array String × Std.HashMap String Nat := Id.run do
    let names := uniq ((List.range nc).filterMap fun c => if placed.getD c false then some (grp.getD c "") else none)
    let mut gi : Std.HashMap String Nat := {}
    for (g, i) in names.zip (List.range names.length) do gi := gi.insert g i
    let mut gadj : Array (List Nat) := Array.replicate names.length []
    for c in List.range nc do
      if !placed.getD c false then continue
      let a := gi.getD (grp.getD c "") 0
      for d in compDeps.getD c #[] do
        if placed.getD d false then
          let b := gi.getD (grp.getD d "") 0
          if a != b then gadj := gadj.modify a (b :: ·)
    let gcomps := sccs names.length (gadj.map fun l => ((l.toArray.qsort (· < ·)).toList.eraseDups.toArray))
    let mut rename : Std.HashMap String String := {}
    let mut rank : Std.HashMap String Nat := {}
    for r in List.range gcomps.size do
      let members := (gcomps.getD r #[]).toList.map fun i => names.getD i ""
      let least := (sortStrs members).headD ""
      let nm := if members.length > 1 then least ++ "_cyc" else least
      rank := rank.insert nm r
      for m in members do rename := rename.insert m nm
    (grp.map fun g => rename.getD g g, rank)
  let (grp1, rank1) := condense grp placed
  grp := grp1
  -- step 4: the free components, callees first
  let mut rank : Std.HashMap String Nat := rank1
  for c in List.range nc do
    if compRoot.getD c false || placed.getD c false then continue
    let cands := (compDeps.getD c #[]).toList.filterMap fun d =>
      if placed.getD d false then some (grp.getD d "") else none
    let best := cands.foldl (fun (acc : Option String) g => match acc with
      | none => some g
      | some a =>
        let ra := rank.getD a 0
        let rg := rank.getD g 0
        if rg > ra || (rg == ra && g < a) then some g else some a) none
    let g := match best with
      | some g => g
      | none =>
        let h := groupOfNs (compHome.getD c "")
        if !rank.contains h && rank.contains (h ++ "_cyc") then h ++ "_cyc" else h
    if !rank.contains g then rank := rank.insert g 0
    grp := grp.setIfInBounds c g
    placed := placed.setIfInBounds c true
  -- step 5: cycles again, then the bound
  let (grp2, _) := condense grp placed
  grp := grp2
  let groupNames := uniq ((List.range nc).filterMap fun c => if placed.getD c false then some (grp.getD c "") else none)
  -- the units: each group's components in callee-first order, cut into chunks of at most `bound`
  let mut unitOf : Array String := Array.replicate nc ""
  let mut units : Array (String × List Nat) := #[]
  for g in groupNames do
    let cs := (List.range nc).filter fun c => placed.getD c false && grp.getD c "" == g
    let mut chunks : Array (List Nat) := #[]
    let mut cur : List Nat := []
    let mut w := 0
    for c in cs do
      let cw := compWeight.getD c 0
      if !cur.isEmpty && w + cw > bound then
        chunks := chunks.push cur.reverse
        cur := []
        w := 0
      cur := c :: cur
      w := w + cw
    if !cur.isEmpty then chunks := chunks.push cur.reverse
    let base := unitName g
    let base := if reserved.contains base then base ++ "_ns" else base
    for (ch, k) in chunks.toList.zip (List.range chunks.size) do
      let nm := if chunks.size > 1 then base ++ "_" ++ toString (k + 1) else base
      units := units.push (nm, ch)
      for c in ch do unitOf := unitOf.setIfInBounds c nm
  -- two groups with one unit name (`a.b` and `a_b`) get the hash of the group's name after it
  let counts := units.foldl (fun (m : Std.HashMap String Nat) (nm, _) => m.insert nm (m.getD nm 0 + 1)) {}
  let mut fixName : Std.HashMap Nat String := {}
  for c in List.range nc do
    let nm := unitOf.getD c ""
    if counts.getD nm 0 > 1 then
      fixName := fixName.insert c (nm ++ "_" ++ String.ofList ((Noema.Hash.sha256HexBA (grp.getD c "").toUTF8).toList.take 8))
  unitOf := unitOf.mapIdx fun c nm => fixName.getD c nm
  -- dependencies between units, then their closure
  let unitNames := uniq ((List.range nc).filterMap fun c => if compRoot.getD c false then none else some (unitOf.getD c ""))
  let mut direct : Std.HashMap String (List String) := {}
  for c in List.range nc do
    if compRoot.getD c false then continue
    let u := unitOf.getD c ""
    for d in compDeps.getD c #[] do
      if compRoot.getD d false then continue
      let v := unitOf.getD d ""
      if v != u then direct := direct.insert u (v :: direct.getD u [])
  let direct1 := direct.fold (fun (h : Std.HashMap String (List String)) k vs => h.insert k (uniq vs)) {}
  let fuel := 2 * direct1.fold (fun a _ vs => a + vs.length) 0 + unitNames.length + 1
  let mut closure : Std.HashMap String (List String) := {}
  for u in unitNames do
    let mut seen : Std.HashMap String Unit := {}
    let mut todo := direct1.getD u []
    for _ in List.range fuel do
      match todo with
      | [] => break
      | v :: rest =>
        todo := rest
        if !seen.contains v then
          seen := seen.insert v ()
          todo := direct1.getD v [] ++ todo
    closure := closure.insert u (sortStrs (seen.toList.map (·.1)))
  let membersOf (pred : Nat → Bool) : List String :=
    sortStrs ((List.range nc).filter pred |>.flatMap fun c => (comps.getD c #[]).toList.map fun v => (itemAt v).name)
  let nsOf (pred : Nat → Bool) : List String :=
    uniq ((List.range nc).filter pred |>.flatMap fun c => (comps.getD c #[]).toList.map fun v => (itemAt v).place.home)
  let weightOf (pred : Nat → Bool) : Nat := (List.range nc).filter pred |>.foldl (fun a c => a + compWeight.getD c 0) 0
  let out := unitNames.map fun u =>
    let p := fun c => !compRoot.getD c false && unitOf.getD c "" == u
    { name := u, members := membersOf p, deps := closure.getD u [], weight := weightOf p, namespaces := nsOf p : Part }
  let rp := fun c => compRoot.getD c false
  { units := out, root := { name := "", members := membersOf rp, deps := unitNames, weight := weightOf rp, namespaces := [] } }

end Codegen.Partition
