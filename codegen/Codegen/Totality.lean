import Std.Data.HashMap
import Std.Data.HashSet
import Noema.Core.Syntax
/-!
# `Codegen.Totality`: what an application may reach (WG-6874, `docs/design/app-runtime.md` section 7.1)

An application is refused unless `init`, `step`, `view` and `done` (and everything they reach) are free of aborts
(`fail` of any message: `unreachable`, holes, refusals) and every recursion is either tail-only or carries a declared
depth bound.  The `job` export may fail (a failure is `JobFailed`), but its recursion is checked the same way.

**The call graph.**  One node per definition reached and one per `fn` inside a definition that is not part of the
definition's leading chain of parameters (the lambda-lifted functions of the lowering; a lambda node is named
`DEF#k`).  Edges:

* `call`: a direct application of a definition (a `ref`, or the definition's own self variable) to at least its
  number of parameters; tail when it is exactly that number and the application is in tail position;
* `inner`: an application of an inner self variable of a curried chain (never tail);
* `value`: a definition used as a value or partially applied (it becomes a candidate of unknown calls);
* `konst`: a constant (a definition with no parameters) evaluated;
* `create`: a lambda created;
* `cha`: an application of any other function value, to every candidate (a definition used as a value, or a lambda)
  whose type, after dropping a prefix of its parameters, matches the applied value's type (type variables and
  effects match anything).  This covers closures kept in data and taken out later.

The walk takes every branch: nothing is pruned by a condition.  A candidate is always reached through its `value` or
`create` edge, so the `cha` edges add cycles, never new nodes.

**Recursion.**  Every strongly connected component with a cycle is *tail-only* (every edge inside is a tail `call`,
no member is a constant) or *bounded* (every member's definition has a `bounded(depth(N))` note, `N <= maxDepth`; the
component's bound is the least) or refused.  A local function that calls itself only in tail position is first lifted
to a definition (`liftLoops`, section "Local tail loops"), so its cycle is a definition's self tail call.
-/
namespace Codegen.Totality

open Noema

/-- The largest depth bound a `bounded(depth(N))` note may declare. -/
def maxDepth : Nat := 512

/-- The depth bounds of the standard library's own non-tail recursion (the library's definitions carry no notes): the
BLAKE3 tree splits its chunks in halves, so its depth is the logarithm of the chunk count, and an input is at most
`2^30` bytes (the allocation limit), which is `2^20` chunks of 1024 bytes: 21 levels, declared as 32. -/
def stdBound (d : String) : Option Nat :=
  if d == "std.blake3.node" then some 32 else none

/-- The most nodes walked at their own type arguments; later ones are walked generically (polymorphic recursion). -/
def maxInstances : Nat := 200000

/-- Where a function value given as an argument comes from. -/
inductive Src where
  /-- a definition (at its instance) or a lambda node -/
  | cand (node : String)
  /-- the value of a parameter of a node -/
  | param (node : String) (index : Nat)
  /-- anything of this type (taken out of data, returned by a call, ...) -/
  | top (ty : Ty)

inductive Slot where
  | val
  /-- the self variable of level `level` (1 = the whole chain) of the node's leading chain of parameters -/
  | self (node : String) (level : Nat)
  /-- parameter `index` (0 = the first) of the node's leading chain -/
  | param (node : String) (index : Nat)
  /-- a `let` of a function value whose source is known -/
  | known (src : Src)

inductive EKind where
  | call (tail : Bool)
  | inner
  | value
  | konst
  | create
  | cha
  deriving BEq, Inhabited

def EKind.text : EKind → String
  | .call true => "tail call"
  | .call false => "call"
  | .inner => "call of a partial self application"
  | .value => "use as a value"
  | .konst => "constant"
  | .create => "closure"
  | .cha => "call of a function value"

structure Edge where
  src : String
  dst : String
  kind : EKind

structure Cand where
  node : String
  ty : Ty
  arity : Nat

structure WS where
  edges : Array Edge := #[]
  /-- node, message -/
  fails : Array (String × String) := #[]
  cands : Array Cand := #[]
  /-- node, the type of the applied value -/
  unknown : Array (String × Ty) := #[]
  next : Nat := 0
  /-- node -> the definition it belongs to -/
  owner : Std.HashMap String String := {}
  /-- node -> arity of its leading chain (a lambda node: 1) -/
  arity : Std.HashMap String Nat := {}
  /-- a definition's node at type arguments -> the definition and the arguments (one node per instance, so a generic
  definition's calls of function values have the instance's types) -/
  insts : Std.HashMap String (DefId × List Ty × List (Nat × String)) := {}
  /-- lambda node -> the node that created it -/
  creator : Std.HashMap String String := {}
  /-- the values given to a parameter at direct calls: (callee node, parameter index), source -/
  flows : Array ((String × Nat) × Src) := #[]
  /-- calls of a function parameter: the calling node (the parameter's node or a lambda inside it), the parameter's
  node and index, its type -/
  pcalls : Array (String × String × Nat × Ty × Nat) := #[]
  /-- calls of a known function value: the calling node, the value's node, its type, the number of arguments -/
  vcalls : Array (String × String × Ty × Nat) := #[]
  problems : Array String := #[]

abbrev W := StateM WS

def addEdge (src dst : String) (k : EKind) : W Unit :=
  modify fun s => { s with edges := s.edges.push { src, dst, kind := k } }

/-- Whether a node is a lambda's (`DEF#k`), not a definition's (`DEF`, `DEF|[types]`, `DEF{k=value}`). -/
def isLambda (n : String) : Bool := ((n.splitOn "{").headD n).contains '#'

/-- The node of definition `d` at type arguments `targs`, with function parameters bound to known values (`binds`:
parameter index, value node), recorded in the instance table.  One node per binding is what tells two callers of a
higher-order definition apart (`any p` called with `p := f` and with `p := g` are two nodes). -/
def instNode (d : DefId) (targs : List Ty) (binds : List (Nat × String) := []) : W String := do
  let base := if targs.isEmpty then d else d ++ "|" ++ Ty.fmtList targs
  let n := if binds.isEmpty then base
    else base ++ "{" ++ ",".intercalate (binds.map fun (k, c) => toString k ++ "=" ++ c) ++ "}"
  modify fun s => { s with insts := s.insts.insert n (d, targs, binds) }
  pure n

/-! ## Types -/

/-- The leading chain of `fn`s of a body: the parameter types, effects and result types, and what is under them. -/
def chain : Nat → Expr → List Ty × Expr
  | 0, e => ([], e)
  | f + 1, .fn dom eff cod b =>
    let (ps, r) := chain f b
    (.arrow dom eff cod :: ps, r)
  | _, e => ([], e)

def arityOf (P : Program) (d : DefId) : Nat :=
  match P.def? d with
  | some dd => (chain 64 dd.body).1.length
  | none => 0

def codOf : Ty → Option Ty
  | .arrow _ _ c => some c
  | _ => none

mutual
/-- The type of an expression in a context, without checking it (the program is checked before emission). -/
def tyOf : Nat → Program → List Ty → Expr → Option Ty
  | 0, _, _, _ => none
  | f + 1, P, Γ, e =>
    match e with
    | .var i => Γ[i]?
    | .lit l => some l.ty
    | .fn dom eff cod _ => some (.arrow dom eff cod)
    | .app g _ => (tyOf f P Γ g).bind codOf
    | .letE v b => (tyOf f P Γ v).bind fun a => tyOf f P (a :: Γ) b
    | .ref d targs => (P.def? d).map fun dd => dd.ty.subst targs
    | .con t targs _ _ => some (.adt t targs)
    | .case s alts =>
      match tyOf f P Γ s, alts with
      | some (.adt t targs), a :: _ =>
        match P.type? t with
        | some td => match td.ctors[0]? with
          | some c => tyOf f P ((c.inst targs).reverse ++ Γ) a
          | none => none
        | none => none
      | _, _ => none
    | .prim p _ => some p.sig.2
    | .ite _ t _ => tyOf f P Γ t
    | .perform op _ => (P.eff? op).map (·.res)
    | .fail τ _ => some τ
end

mutual
/-- Whether two types can be the same: type variables and effects match anything. -/
def tyMatch : Nat → Ty → Ty → Bool
  | 0, _, _ => true
  | _, .tvar _, _ => true
  | _, _, .tvar _ => true
  | f + 1, .array a, .array b => tyMatch f a b
  | f + 1, .arrow a _ c, .arrow b _ d => tyMatch f a b && tyMatch f c d
  | f + 1, .adt n as, .adt m bs => n == m && tyMatchL f as bs
  | _, a, b => a.fmt == b.fmt
def tyMatchL : Nat → List Ty → List Ty → Bool
  | 0, _, _ => true
  | _, [], [] => true
  | f + 1, a :: as, b :: bs => tyMatch f a b && tyMatchL f as bs
  | _, _, _ => false
end

/-- Whether a candidate of type `ct` with `arity` parameters can be the function value of type `t`: `ct` itself or
what is left after applying a prefix of its parameters. -/
def candMatches (ct : Ty) (arity : Nat) (t : Ty) : Bool := Id.run do
  let mut cur := ct
  for _ in [0:max arity 1] do
    if tyMatch 64 cur t then return true
    match cur with
    | .arrow _ _ c => cur := c
    | _ => return false
  return false

/-! ## The walk -/

/-- The head and the arguments (in order) of an application. -/
def spine : Nat → Expr → Expr × List Expr
  | 0, e => (e, [])
  | f + 1, .app g a => let (h, as) := spine f g; (h, as ++ [a])
  | _, e => (e, [])

def newLambda (owner : String) (node : String) : W String := do
  let s ← get
  let n := owner ++ "#" ++ toString s.next
  set { s with next := s.next + 1, owner := s.owner.insert n owner, arity := s.arity.insert n 1,
               creator := s.creator.insert n node }
  pure n

def noteUnknown (node : String) (t : Option Ty) : W Unit :=
  match t with
  | some t => modify fun s => { s with unknown := s.unknown.push (node, t) }
  | none => modify fun s => { s with problems := s.problems.push s!"totality.type: def {node}: the type of an applied value is not known" }

/-- Apply `n` arguments to a value of type `t`: the type of the result. -/
def applyN : Nat → Ty → Option Ty
  | 0, t => some t
  | n + 1, .arrow _ _ c => applyN n c
  | _, _ => none

/-- A call of an unknown function value of type `t` with `n` arguments: the value, and the function values its
partial applications return, are each called. -/
def unknownN (node : String) (t : Ty) (n : Nat) : W Unit := do
  for k in [0:max n 1] do
    match applyN k t with
    | some u@(.arrow ..) => modify fun s => { s with unknown := s.unknown.push (node, u) }
    | _ => pure ()

/-- `unknownN` of a type that may not be known (a problem when it is not). -/
def unknownO (node : String) (t : Option Ty) (n : Nat) : W Unit := do
  match t with
  | some t => unknownN node t n
  | none => modify fun s => { s with problems := s.problems.push s!"totality.type: def {node}: the type of an applied value is not known" }

/-- The source of an argument (other than a literal function) given at a direct call. -/
def srcOf (P : Program) (Γ : List (Ty × Slot)) (a : Expr) : W Src := do
  let tys := Γ.map (·.1)
  let top : Src := .top ((tyOf 4096 P tys a).getD .unit)
  match a with
  | .ref d targs => if arityOf P d == 0 then pure top else pure (.cand (← instNode d targs))
  | .var i =>
    match Γ[i]? with
    | some (_, .param x k) => pure (.param x k)
    | some (_, .self x 1) => pure (.cand x)
    | some (_, .known (.top _)) => pure top
    | some (_, .known sr) => pure sr
    | _ => pure top
  | .app _ _ =>
    match spine 4096 a with
    | (.ref d targs, xs) => if xs.length < arityOf P d then pure (.cand (← instNode d targs)) else pure top
    | _ => pure top
  | _ => pure top

mutual
/-- Walk `e` of node `node` (of definition `owner`) in the context `Γ`; `tail` when its value is the node's result. -/
def walk : Nat → Program → String → String → List (Ty × Slot) → Bool → Expr → W Unit
  | 0, _, _, node, _, _, _ => modify fun s => { s with problems := s.problems.push s!"totality.depth: def {node}: the body is too deep to walk" }
  | f + 1, P, owner, node, Γ, tail, e => do
    let tys := Γ.map (·.1)
    match e with
    | .var i =>
      match Γ[i]? with
      | some (t, .self n k) => do
        addEdge node n .value
        -- the whole function, used as a value, is a candidate of calls of function values
        if k == 1 then modify fun s => { s with cands := s.cands.push { node := n, ty := t, arity := s.arity.getD n 1 } }
      | _ => pure ()
    | .lit _ => pure ()
    | .fn dom eff cod b => do
      let l ← lambda f P owner node Γ dom eff cod b
      let _ := l
      pure ()
    | .app _ _ => do
      let (h, args) := spine 4096 e
      -- the source of each argument (a function value given to a parameter is followed to its calls)
      let mut srcs : Array Src := #[]
      for a in args do
        match a with
        | .fn dom eff cod b => do
          let l ← lambda f P owner node Γ dom eff cod b
          srcs := srcs.push (.cand l)
        | _ => do
          walk f P owner node Γ false a
          srcs := srcs.push (← srcOf P Γ a)
      let n := args.length
      match h with
      | .ref d targs =>
        let ar := arityOf P d
        -- a known function value given to a parameter specialises the callee (one level: a value bound in a node
        -- that is itself specialised is not bound again, so the nodes stay finite)
        let st0 ← get
        let bindable (c : String) : Bool :=
          !c.contains '{' && (!isLambda c || !((st0.creator.getD c "").contains '{'))
        let mut binds : List (Nat × String) := []
        if !node.contains '{' then
          for k in [0:min n ar] do
            match srcs[k]? with
            | some (.cand c) => if bindable c then binds := binds ++ [(k, c)]
            | _ => pure ()
        let dn ← instNode d targs binds
        for k in [0:min n ar] do
          if binds.any (·.1 == k) then continue
          match srcs[k]? with
          | some sr => modify fun s => { s with flows := s.flows.push ((dn, k), sr) }
          | none => pure ()
        if ar == 0 then do
          addEdge node dn .konst
          unknownO node (tyOf 4096 P tys h) n
        else if n ≥ ar then do
          addEdge node dn (.call (tail && n == ar))
          if n > ar then unknownO node ((P.def? d).bind fun dd => applyN ar (dd.ty.subst targs)) (n - ar)
        else do
          addEdge node dn .value
          match P.def? d with
          | some dd => modify fun s => { s with cands := s.cands.push { node := dn, ty := dd.ty.subst targs, arity := ar } }
          | none => pure ()
      | .var i =>
        match Γ[i]? with
        | some (t, .self x level) =>
          let ar := (← get).arity.getD x 1
          -- the arguments of a self call go to the parameters from this level on
          for k in [0:n] do
            if level - 1 + k < ar then
              match srcs[k]? with
              | some sr => modify fun s => { s with flows := s.flows.push ((x, level - 1 + k), sr) }
              | none => pure ()
          if level == 1 && n ≥ ar then do
            addEdge node x (.call (tail && n == ar))
            if n > ar then unknownO node (applyN ar t) (n - ar)
          else addEdge node x .inner
        | some (t, .val) => unknownN node t n
        | some (t, .param x k) => modify fun s => { s with pcalls := s.pcalls.push (node, x, k, t, n) }
        | some (t, .known sr) =>
          match sr with
          | .cand c => modify fun s => { s with vcalls := s.vcalls.push (node, c, t, n) }
          | .param x k => modify fun s => { s with pcalls := s.pcalls.push (node, x, k, t, n) }
          | .top _ => unknownN node t n
        | none => modify fun s => { s with problems := s.problems.push s!"totality.type: def {owner}: an unbound variable" }
      | .fn dom eff cod b => do
        let l ← inlineFn f P owner node Γ (.fn dom eff cod b)
        addEdge node l (.call false)
        let ar := (← get).arity.getD l 1
        if n > ar then unknownO node (applyN ar (.arrow dom eff cod)) (n - ar)
      | _ => do
        walk f P owner node Γ false h
        unknownO node (tyOf 4096 P tys h) n
    | .letE v b => do
      -- a function value bound by `let` keeps its source, so its calls go where it comes from
      let sl ← match v with
        | .fn dom eff cod b' => do
          let l ← lambda f P owner node Γ dom eff cod b'
          pure (Slot.known (.cand l))
        | _ => do
          walk f P owner node Γ false v
          match tyOf 4096 P tys v with
          | some (.arrow ..) => pure (Slot.known (← srcOf P Γ v))
          | _ => pure Slot.val
      match tyOf 4096 P tys v with
      | some t => walk f P owner node ((t, sl) :: Γ) tail b
      | none => modify fun s => { s with problems := s.problems.push s!"totality.type: def {owner}: the type of a let is not known" }
    | .ref d targs => do
      let ar := arityOf P d
      let dn ← instNode d targs
      if ar == 0 then addEdge node dn .konst
      else do
        addEdge node dn .value
        match P.def? d with
        | some dd => modify fun s => { s with cands := s.cands.push { node := dn, ty := dd.ty.subst targs, arity := ar } }
        | none => pure ()
    | .con _ _ _ args => walkL f P owner node Γ args
    | .case sc alts => do
      walk f P owner node Γ false sc
      match tyOf 4096 P tys sc with
      | some (.adt t targs) =>
        match P.type? t with
        | some td => walkAlts f P owner node Γ tail (td.ctors.map (·.inst targs)) alts
        | none => modify fun s => { s with problems := s.problems.push s!"totality.type: def {owner}: unknown type {t}" }
      | _ => modify fun s => { s with problems := s.problems.push s!"totality.type: def {owner}: the type of a case is not known" }
    | .prim p args => do
      -- a literal function given to a fold or a map is called by it and never kept: it is one node with its whole
      -- chain of parameters, and not a candidate of calls of function values (any other primitive may store it)
      let calls := match p with | .arrFold .. | .arrMap .. | .arrFoldK .. | .arrMapK .. => true | _ => false
      for a in args do
        match a with
        | .fn .. => if !calls then walk f P owner node Γ false a else do
          let l ← inlineFn f P owner node Γ a
          addEdge node l (.call false)
        | _ => walk f P owner node Γ false a
      -- a primitive that takes a function value (a fold, a map) calls it: a value that is not a literal function or
      -- a definition is an unknown call
      for a in args do
        match a with
        | .fn .. | .ref .. => pure ()
        | _ =>
          if calls then
            match tyOf 4096 P tys a with
            | some t@(.arrow ..) =>
              match ← srcOf P Γ a with
              | .cand c => modify fun s => { s with vcalls := s.vcalls.push (node, c, t, 2) }
              | .param x k => modify fun s => { s with pcalls := s.pcalls.push (node, x, k, t, 2) }
              | .top _ => unknownN node t 2
            | _ => pure ()
    | .ite c t el => do
      walk f P owner node Γ false c
      walk f P owner node Γ tail t
      walk f P owner node Γ tail el
    | .perform _ a => walk f P owner node Γ false a
    | .fail _ m => modify fun s => { s with fails := s.fails.push (node, m) }
def walkL : Nat → Program → String → String → List (Ty × Slot) → List Expr → W Unit
  | 0, _, _, _, _, _ => pure ()
  | _, _, _, _, _, [] => pure ()
  | f + 1, P, owner, node, Γ, e :: es => do
    walk f P owner node Γ false e
    walkL f P owner node Γ es
def walkAlts : Nat → Program → String → String → List (Ty × Slot) → Bool → List (List Ty) → List Expr → W Unit
  | 0, _, _, _, _, _, _, _ => pure ()
  | f + 1, P, owner, node, Γ, tail, fs :: fss, a :: as => do
    walk f P owner node ((fs.reverse.map fun t => (t, Slot.val)) ++ Γ) tail a
    walkAlts f P owner node Γ tail fss as
  | _, _, _, _, _, _, _, _ => pure ()
/-- A lambda node for `fn dom eff cod b` created by `node`: the creation edge, the candidate, and its body. -/
def lambda : Nat → Program → String → String → List (Ty × Slot) → Ty → List EffId → Ty → Expr → W String
  | 0, _, _, _, _, _, _, _, _ => pure ""
  | f + 1, P, owner, node, Γ, dom, eff, cod, b => do
    let l ← newLambda owner node
    let t := Ty.arrow dom eff cod
    addEdge node l .create
    modify fun s => { s with cands := s.cands.push { node := l, ty := t, arity := 1 } }
    walk f P owner l ((dom, .val) :: (t, .self l 1) :: Γ) true b
    pure l
/-- A literal function that does not escape (given to a primitive, or applied where it is written): one node for its
whole chain of parameters, created by `node`, and not a candidate. -/
def inlineFn : Nat → Program → String → String → List (Ty × Slot) → Expr → W String
  | 0, _, _, _, _, _ => pure ""
  | f + 1, P, owner, node, Γ, e => do
    let l ← newLambda owner node
    let (ts, body) := chain 64 e
    let Γ' := (ts.zip (List.range ts.length)).foldl (fun Γ (t, k) =>
      match t with
      | .arrow dom _ _ => (dom, Slot.val) :: (t, Slot.self l (k + 1)) :: Γ
      | _ => Γ) Γ
    modify fun s => { s with arity := s.arity.insert l ts.length }
    addEdge node l .create
    walk f P owner l Γ' true body
    pure l
end

/-- Walk definition `d` at type arguments `targs` as node `node`: its leading chain's parameters and self variables,
then its body. -/
def walkDef (P : Program) (node : String) (d : DefId) (targs : List Ty) (binds : List (Nat × String)) : W Unit := do
  match P.def? d with
  | none => modify fun s => { s with problems := s.problems.push s!"totality.missing: def {d} is not in the program" }
  | some dd =>
    let (ts, body) := chain 64 (Expr.substTy targs dd.body)
    let ps := (ts.zip (List.range ts.length)).foldl (fun Γ (t, k) =>
      let sl := match binds.find? (·.1 == k) with
        | some (_, c) => Slot.known (.cand c)
        | none => Slot.param node k
      match t with
      | .arrow dom _ _ => (dom, sl) :: (t, Slot.self node (k + 1)) :: Γ
      | _ => Γ) []
    modify fun s => { s with owner := s.owner.insert node d, arity := s.arity.insert node ts.length }
    walk 100000 P d node ps true body

/-! ## Reachability and components -/

/-- Every definition reached from the roots (through any edge to a definition), walked. -/
def walkAll (P : Program) (roots : List DefId) : WS := Id.run do
  let mut st : WS := {}
  let mut seen : Std.HashSet String := {}
  let mut todo : Array String := roots.toArray
  let mut i := 0
  for _ in [0:4000000] do
    if i ≥ todo.size then break
    let n := todo[i]?.getD ""
    i := i + 1
    if seen.contains n then continue
    seen := seen.insert n
    -- a node beyond the instance limit is walked as its definition's generic body (types with variables match any)
    let (d, targs, binds) := if seen.size > maxInstances then ((st.insts.get? n).map (·.1) |>.getD n, [], [])
      else st.insts.getD n (n, [], [])
    let before := st.edges.size
    st := ((walkDef P n d targs binds).run st).2
    for k in [before:st.edges.size] do
      let some e := st.edges[k]? | continue
      if !isLambda e.dst && !seen.contains e.dst then todo := todo.push e.dst
  return st

/-- The values each function parameter can hold: the candidates given at its direct calls, and whether it can hold
anything of its type (a value from data, a call's result, or a parameter of a node that is itself called through a
function value or is a root, whose arguments are not known). -/
def paramValues (st : WS) (roots : List String) : Std.HashMap (String × Nat) (Std.HashSet String × Bool) := Id.run do
  let mut isCand : Std.HashSet String := {}
  for c in st.cands do isCand := isCand.insert c.node
  let mut vals : Std.HashMap (String × Nat) (Std.HashSet String × Bool) := {}
  -- (from) -> (to): the value of parameter `from` flows into parameter `to`
  let mut deps : Std.HashMap (String × Nat) (Array (String × Nat)) := {}
  for (dst, src) in st.flows do
    let (cs, top) := vals.getD dst ({}, false)
    match src with
    | .cand c => vals := vals.insert dst (cs.insert c, top)
    | .top _ => vals := vals.insert dst (cs, true)
    | .param x j =>
      vals := vals.insert dst (cs, top)
      deps := deps.insert (x, j) ((deps.getD (x, j) #[]).push dst)
  -- a parameter given onward that no direct call feeds holds what its node's callers give it: nothing known, unless
  -- the node is a candidate or a root
  for (k, _) in deps.toList do
    if !vals.contains k then vals := vals.insert k ({}, false)
  -- a parameter of a candidate or a root can hold anything
  for (k, (cs, _)) in vals.toList do
    if isCand.contains k.1 || roots.contains k.1 then vals := vals.insert k (cs, true)
  -- propagate along the parameter-to-parameter flows to a fixed point
  let mut work : Array (String × Nat) := vals.toList.toArray.map (·.1)
  let mut i := 0
  for _ in [0:20000000] do
    if i ≥ work.size then break
    let k := work[i]?.getD ("", 0)
    i := i + 1
    let some (cs, top) := vals.get? k | continue
    for d in deps.getD k #[] do
      let (ds, dtop) := vals.getD d ({}, false)
      let ds' := cs.fold (fun acc c => acc.insert c) ds
      let dtop' := dtop || top
      if ds'.size != ds.size || dtop' != dtop then
        vals := vals.insert d (ds', dtop')
        work := work.push d
  return vals

/-- The edges with the calls of function values added: a call of a parameter goes to the values given to it (and,
when it can hold anything, to every candidate of its type); any other call of a function value goes to every
candidate whose type matches. -/
def withCha (st : WS) (roots : List String) : Array Edge := Id.run do
  let mut es := st.edges
  let mut seenC : Std.HashSet String := {}
  let mut cands : Array Cand := #[]
  for c in st.cands do
    let k := c.node ++ "\x00" ++ c.ty.fmt
    if !seenC.contains k then seenC := seenC.insert k; cands := cands.push c
  let mut isCand : Std.HashSet String := {}
  for c in cands do isCand := isCand.insert c.node
  let vals := paramValues st roots
  let mut unknown : Array (String × Ty) := st.unknown
  let mut seenP : Std.HashSet String := {}
  -- a known value called with more arguments than its own parameters returns a function value that is called
  let overApplied (n : String) (c : String) (t : Ty) (args : Nat) : Array (String × Ty) := Id.run do
    let a := st.arity.getD c 1
    let mut out := #[]
    for k in [a:args] do
      match applyN k t with
      | some u@(.arrow ..) => out := out.push (n, u)
      | _ => pure ()
    return out
  for (n, c, t, args) in st.vcalls do
    es := es.push { src := n, dst := c, kind := .cha }
    unknown := unknown ++ overApplied n c t args
  for (n, x, k, t, args) in st.pcalls do
    let key := n ++ "\x00" ++ x ++ "\x00" ++ toString k ++ "\x00" ++ toString args
    if seenP.contains key then continue
    seenP := seenP.insert key
    let (cs, top) := vals.getD (x, k) ({}, isCand.contains x || roots.contains x)
    for c in cs.toList do
      es := es.push { src := n, dst := c, kind := .cha }
      unknown := unknown ++ overApplied n c t args
    if top || isCand.contains x || roots.contains x then
      for j in [0:max args 1] do
        match applyN j t with
        | some u@(.arrow ..) => unknown := unknown.push (n, u)
        | _ => pure ()
  let mut seenU : Std.HashSet String := {}
  for (n, t) in unknown do
    let k := n ++ "\x00" ++ t.fmt
    if seenU.contains k then continue
    seenU := seenU.insert k
    for c in cands do
      if candMatches c.ty c.arity t then es := es.push { src := n, dst := c.node, kind := .cha }
  return es

/-- Strongly connected components (iterative Tarjan); each with its members. -/
def sccs (nodes : Array String) (adj : Std.HashMap String (Array String)) : Array (Array String) := Id.run do
  let mut index : Std.HashMap String Nat := {}
  let mut low : Std.HashMap String Nat := {}
  let mut onStack : Std.HashSet String := {}
  let mut stack : Array String := #[]
  let mut out : Array (Array String) := #[]
  let mut counter := 0
  for root in nodes do
    if index.contains root then continue
    -- frames: node and the position in its successor list
    let mut work : Array (String × Nat) := #[(root, 0)]
    index := index.insert root counter; low := low.insert root counter; counter := counter + 1
    stack := stack.push root; onStack := onStack.insert root
    for _ in [0:100000000] do
      if work.size == 0 then break
      let some (v, pos) := work.back? | break
      let succ := adj.getD v #[]
      if pos < succ.size then
        work := work.pop.push (v, pos + 1)
        let w := succ[pos]?.getD ""
        if !index.contains w then
          index := index.insert w counter; low := low.insert w counter; counter := counter + 1
          stack := stack.push w; onStack := onStack.insert w
          work := work.push (w, 0)
        else if onStack.contains w then
          low := low.insert v (min (low.getD v 0) (index.getD w 0))
      else
        work := work.pop
        if let some (p, _) := work.back? then
          low := low.insert p (min (low.getD p 0) (low.getD v 0))
        if low.getD v 0 == index.getD v 0 then
          let mut comp : Array String := #[]
          let mut go := true
          for _ in [0:stack.size] do
            if !go then break
            let some w := stack.back? | break
            stack := stack.pop
            onStack := onStack.erase w
            comp := comp.push w
            if w == v then go := false
          out := out.push comp
  return out

/-! ## Local tail loops

A loop translated from Rust (`loop`, `for`) is a local function whose body ends, on the paths that go round again, in a
call of itself: `(LP is fn(Lp, St, T, [], C, fn(G, Rd, ..., ... app(app(Lp, St1), Rd1) ...)), app(app(LP, S0), R0))`.
The lowering turns a definition's self tail calls into a loop (`Kernel.tailLoop`), but a local function is
lambda-lifted to a closure, and a call of itself through its self variable was one call (one Rust frame) per
iteration, and the walk above refused it ("a local function is recursive").  Such a local function is a definition in
all but name, so it is made one: `liftLoops` lifts every local function whose self variable is used only as the head
of a call with exactly the arguments of its leading chain, in tail position of the chain's body (through `ite`
branches, `case` alternatives and the body of a `let`), and whose inner self variables are unused.  The values it
captures become its first parameters (`D/loopN`, of `D`'s type parameters), each self call becomes a call of the new
definition with the captures and the same arguments, and the function value becomes the definition applied to its
captures; a function bound by `let` is put in place of the variable.  The walk then sees a definition's self tail
calls (tail-only), and the lowering makes them a loop like any other.

The run is the same: building a closure cannot fail or perform an effect, a self call evaluated its arguments in order
before entering the body and so does the call of the definition (the captures are variables), and a `let` of a
function value only built that closure.  A local function with any other use of itself (an argument of a call, a
value, a call that is not in tail position, a partial or over-application) is left as it is: it stays a call and the
check refuses it as before.  Only the walk of the check and the lowering read the lifted program; the reference
machine and every other reader keep the stored one. -/

/-- `P` with the definitions `extra` added (they come first). -/
def withDefs (P : Program) (extra : Std.HashMap DefId DefDecl) : Program :=
  { P with def? := fun d => match extra.get? d with | some dd => some dd | none => P.def? d }

/-- The field types of each constructor of the type of the scrutinee `s` (in `Γ`), in the order of `case`'s
alternatives. -/
def altFields (P : Program) (Γ : List Ty) (s : Expr) : Option (List (List Ty)) :=
  match tyOf 4096 P Γ s with
  | some (.adt t targs) => (P.type? t).map fun td => td.ctors.map (·.inst targs)
  | _ => none

/-- The context of the body of a chain of functions of types `ts` (each binds its argument, then itself) over `Γ`. -/
def chainCtx (ts : List Ty) (Γ : List Ty) : List Ty :=
  ts.foldl (fun Γ t => match t with | .arrow dom _ _ => dom :: t :: Γ | _ => Γ) Γ

/-- `e` with the body under its first `m` functions replaced by `nb`. -/
def underChain : Nat → Expr → Expr → Expr
  | m + 1, .fn dom eff cod b, nb => .fn dom eff cod (underChain m b nb)
  | _, _, nb => nb

/-- `g` applied to `args` in order. -/
def appN (g : Expr) (args : List Expr) : Expr := args.foldl .app g

/-- An application of definitions to variables (what a lifted function value is), its variables raised by `k`. -/
def shiftApp (k : Nat) : Expr → Expr
  | .app g a => .app (shiftApp k g) (shiftApp k a)
  | .var i => .var (i + k)
  | e => e

/-- The monad of the variable walk: the variables collected, or why the walk stopped. -/
abbrev VM := StateT (Array Nat) (Except String)

mutual
/-- `e` (in the context `Γ`, where it is `d` binders below where the walk started) with each variable `i` replaced by
`f d i`.  The context gives each `case` alternative its number of fields. -/
def mapVars (P : Program) (f : Nat → Nat → VM Expr) : Nat → List Ty → Nat → Expr → VM Expr
  | 0, _, _, _ => throw "the body is too deep to walk"
  | n + 1, Γ, d, e =>
    match e with
    | .var i => f d i
    | .lit _ | .ref _ _ | .fail _ _ => pure e
    | .fn dom eff cod b => do
      pure (.fn dom eff cod (← mapVars P f n (dom :: .arrow dom eff cod :: Γ) (d + 2) b))
    | .app g a => do pure (.app (← mapVars P f n Γ d g) (← mapVars P f n Γ d a))
    | .letE v b => do
      let some t := tyOf 4096 P Γ v | throw "the type of a let is not known"
      pure (.letE (← mapVars P f n Γ d v) (← mapVars P f n (t :: Γ) (d + 1) b))
    | .con t ts k args => do pure (.con t ts k (← mapVarsL P f n Γ d args))
    | .case s alts => do
      let some fss := altFields P Γ s | throw "the type of a case is not known"
      pure (.case (← mapVars P f n Γ d s) (← mapVarsAlts P f n Γ d fss alts))
    | .prim p args => do pure (.prim p (← mapVarsL P f n Γ d args))
    | .ite c t el => do pure (.ite (← mapVars P f n Γ d c) (← mapVars P f n Γ d t) (← mapVars P f n Γ d el))
    | .perform op a => do pure (.perform op (← mapVars P f n Γ d a))
def mapVarsL (P : Program) (f : Nat → Nat → VM Expr) : Nat → List Ty → Nat → List Expr → VM (List Expr)
  | 0, _, _, _ => throw "the body is too deep to walk"
  | _, _, _, [] => pure []
  | n + 1, Γ, d, e :: es => do pure ((← mapVars P f n Γ d e) :: (← mapVarsL P f n Γ d es))
def mapVarsAlts (P : Program) (f : Nat → Nat → VM Expr) : Nat → List Ty → Nat → List (List Ty) → List Expr →
    VM (List Expr)
  | 0, _, _, _, _ => throw "the body is too deep to walk"
  | _, _, _, _, [] => pure []
  | n + 1, Γ, d, fs :: fss, a :: as => do
    pure ((← mapVars P f n (fs.reverse ++ Γ) (d + fs.length) a) :: (← mapVarsAlts P f n Γ d fss as))
  | _, _, _, [], _ :: _ => throw "a case with more alternatives than constructors"
end

mutual
/-- The number of uses of the variable `x` in `e` (in `Γ`) when every one is a call with exactly `m` arguments in tail
position (`tl`: `e`'s value is the function's result) and none of the variables `os` occurs; `none` otherwise. -/
def tailUses (P : Program) : Nat → List Ty → Nat → List Nat → Nat → Bool → Expr → Option Nat
  | 0, _, _, _, _, _, _ => none
  | n + 1, Γ, x, os, m, tl, e =>
    match e with
    | .var i => if i == x || os.contains i then none else some 0
    | .lit _ | .ref _ _ | .fail _ _ => some 0
    | .app _ _ =>
      let (h, args) := spine 4096 e
      match h with
      | .var i =>
        if i == x then
          if tl && args.length == m then (tailUsesL P n Γ x os m args).map (· + 1) else none
        else if os.contains i then none
        else tailUsesL P n Γ x os m args
      | _ => do
        let a ← tailUses P n Γ x os m false h
        let b ← tailUsesL P n Γ x os m args
        pure (a + b)
    | .fn dom eff cod b => tailUses P n (dom :: .arrow dom eff cod :: Γ) (x + 2) (os.map (· + 2)) m false b
    | .letE v b => do
      let t ← tyOf 4096 P Γ v
      let a ← tailUses P n Γ x os m false v
      let c ← tailUses P n (t :: Γ) (x + 1) (os.map (· + 1)) m tl b
      pure (a + c)
    | .con _ _ _ args => tailUsesL P n Γ x os m args
    | .case s alts => do
      let fss ← altFields P Γ s
      let a ← tailUses P n Γ x os m false s
      let c ← tailUsesAlts P n Γ x os m tl fss alts
      pure (a + c)
    | .prim _ args => tailUsesL P n Γ x os m args
    | .ite c t el => do
      let a ← tailUses P n Γ x os m false c
      let b ← tailUses P n Γ x os m tl t
      let c ← tailUses P n Γ x os m tl el
      pure (a + b + c)
    | .perform _ a => tailUses P n Γ x os m false a
def tailUsesL (P : Program) : Nat → List Ty → Nat → List Nat → Nat → List Expr → Option Nat
  | 0, _, _, _, _, _ => none
  | _, _, _, _, _, [] => some 0
  | n + 1, Γ, x, os, m, e :: es => do
    let a ← tailUses P n Γ x os m false e
    let b ← tailUsesL P n Γ x os m es
    pure (a + b)
def tailUsesAlts (P : Program) : Nat → List Ty → Nat → List Nat → Nat → Bool → List (List Ty) → List Expr → Option Nat
  | 0, _, _, _, _, _, _, _ => none
  | _, _, _, _, _, _, _, [] => some 0
  | n + 1, Γ, x, os, m, tl, fs :: fss, a :: as => do
    let k := fs.length
    let b ← tailUses P n (fs.reverse ++ Γ) (x + k) (os.map (· + k)) m tl a
    let c ← tailUsesAlts P n Γ x os m tl fss as
    pure (b + c)
  | _, _, _, _, _, _, [], _ :: _ => none
end

/-- The state of the lifting of one definition's body. -/
structure LS where
  /-- the definition whose body is walked: the lifted functions are named after it -/
  owner : DefId
  /-- its number of type parameters (the lifted functions have the same) -/
  params : Nat
  /-- every definition lifted so far (of this walk and the earlier ones) -/
  extra : Std.HashMap DefId DefDecl
  /-- the definitions this walk lifted -/
  lifted : Array DefId := #[]

abbrev LM := StateT LS (Except String)

def liftVM {α : Type} (x : VM α) : LM α := do
  match x.run #[] with
  | .ok (a, _) => pure a
  | .error e => throw e

/-- A fresh name for a function lifted out of the owner: `OWNER/loopN`. -/
def loopName (P : Program) : LM DefId := do
  let s ← get
  let Pc := withDefs P s.extra
  for k in [0:100000] do
    let name := s.owner ++ "/loop" ++ toString k
    if (Pc.def? name).isNone then return name
  -- Abort this owner's walk instead of shadowing an unchecked definition.
  throw "no fresh local loop name within the search limit"

/-- Lift the local function `e` (a `fn`, in `Γ`) when it is a tail loop: the expression that replaces it (the new
definition applied to the captured variables); `none` when it is not one. -/
def liftFnE (P : Program) (Γ : List Ty) (e : Expr) : LM (Option Expr) := do
  let .fn dom eff cod _ := e | return none
  let Pc := withDefs P (← get).extra
  let (ts, body) := chain 64 e
  let m := ts.length
  -- in the chain's body the outermost function's self variable is `2m - 1`, the inner ones' `1, 3, ..., 2m - 3`
  let uses := tailUses Pc 100000 (chainCtx ts Γ) (2 * m - 1) ((List.range (m - 1)).map (2 * · + 1)) m true body
  match uses with
  | some (_ + 1) => pure ()
  | _ => return none
  -- the captured variables, outermost parameter first (ascending index)
  let fv ← match ((mapVars Pc (fun d i => do
      if i ≥ d then modify fun a => if a.contains (i - d) then a else a.push (i - d)
      pure (.var i)) 100000 Γ 0 e).run #[]) with
    | .ok (_, fv) => pure fv
    | .error err => throw err
  let caps := fv.qsort (· < ·) |>.toList
  let k := caps.length
  let some capTys := caps.mapM (Γ[·]?) | return none
  let name ← loopName P
  let s ← get
  let ref0 : Expr := .ref name ((List.range s.params).map Ty.tvar)
  -- capture `j` (0 = outermost) is the variable `2(k - 1 - j)` under the captures' functions
  let capVar (d : Nat) (c : Nat) : Option Expr := (caps.idxOf? c).map fun j => .var (2 * (k - 1 - j) + d)
  let body' ← liftVM (mapVars Pc (fun d i =>
      if i ≥ d then
        match capVar d (i - d) with
        | some v => pure v
        | none => throw "a captured variable is missing"
      else if i + 1 == d then pure (appN ref0 ((List.range k).map fun j => .var (2 * (k - 1 - j) + d)))
      else pure (.var i)) 100000 Γ 0 e)
  let (bodyL, tyL) := capTys.foldr (fun t (b, bt) => (Expr.fn t [] bt b, Ty.arrow t [] bt)) (body', Ty.arrow dom eff cod)
  modify fun s => { s with extra := s.extra.insert name { params := s.params, ty := tyL, body := bodyL },
                           lifted := s.lifted.push name }
  pure (some (appN ref0 (caps.map Expr.var)))

mutual
/-- `e` (in `Γ`) with its local tail loops lifted (`liftFnE`), outermost first; the lifted definitions are walked in
turn by `liftLoops`. -/
def liftIn (P : Program) : Nat → List Ty → Expr → LM Expr
  | 0, _, _ => throw "the body is too deep to walk"
  | n + 1, Γ, e => do
    let Pc := withDefs P (← get).extra
    match e with
    | .var _ | .lit _ | .ref _ _ | .fail _ _ => pure e
    | .fn dom eff cod b =>
      match ← liftFnE P Γ e with
      | some r => pure r
      | none => pure (.fn dom eff cod (← liftIn P n (dom :: .arrow dom eff cod :: Γ) b))
    | .app g a => do pure (.app (← liftIn P n Γ g) (← liftIn P n Γ a))
    | .letE v b => do
      let some t := tyOf 4096 Pc Γ v | throw "the type of a let is not known"
      match ← liftFnE P Γ v with
      | some r =>
        -- the function bound by the let is its lifted definition applied to its captures: put in place of the variable
        let b' ← liftVM (mapVars Pc (fun d i =>
            if i == d then pure (shiftApp d r) else if i > d then pure (.var (i - 1)) else pure (.var i))
          100000 (t :: Γ) 0 b)
        liftIn P n Γ b'
      | none => pure (.letE (← liftIn P n Γ v) (← liftIn P n (t :: Γ) b))
    | .con ty ts k args => do pure (.con ty ts k (← liftInL P n Γ args))
    | .case s alts => do
      let some fss := altFields Pc Γ s | throw "the type of a case is not known"
      pure (.case (← liftIn P n Γ s) (← liftInAlts P n Γ fss alts))
    | .prim p args => do pure (.prim p (← liftInL P n Γ args))
    | .ite c t el => do pure (.ite (← liftIn P n Γ c) (← liftIn P n Γ t) (← liftIn P n Γ el))
    | .perform op a => do pure (.perform op (← liftIn P n Γ a))
def liftInL (P : Program) : Nat → List Ty → List Expr → LM (List Expr)
  | 0, _, _ => throw "the body is too deep to walk"
  | _, _, [] => pure []
  | n + 1, Γ, e :: es => do pure ((← liftIn P n Γ e) :: (← liftInL P n Γ es))
def liftInAlts (P : Program) : Nat → List Ty → List (List Ty) → List Expr → LM (List Expr)
  | 0, _, _, _ => throw "the body is too deep to walk"
  | _, _, _, [] => pure []
  | n + 1, Γ, fs :: fss, a :: as => do pure ((← liftIn P n (fs.reverse ++ Γ) a) :: (← liftInAlts P n Γ fss as))
  | _, _, [], _ :: _ => throw "a case with more alternatives than constructors"
end

mutual
/-- The definitions `e` refers to. -/
def refsOf : Nat → Expr → Array DefId → Array DefId
  | 0, _, acc => acc
  | n + 1, e, acc =>
    match e with
    | .ref d _ => if acc.contains d then acc else acc.push d
    | .var _ | .lit _ | .fail _ _ => acc
    | .fn _ _ _ b | .perform _ b => refsOf n b acc
    | .app g a | .letE g a => refsOf n a (refsOf n g acc)
    | .con _ _ _ args | .prim _ args => refsOfL n args acc
    | .case s alts => refsOfL n alts (refsOf n s acc)
    | .ite c t el => refsOf n el (refsOf n t (refsOf n c acc))
def refsOfL : Nat → List Expr → Array DefId → Array DefId
  | 0, _, acc => acc
  | _, [], acc => acc
  | n + 1, e :: es, acc => refsOfL n es (refsOf n e acc)
end

/-- `P` with the local tail loops of every definition reached from `roots` lifted to definitions (see above).  A
definition whose body cannot be walked (a type the walk cannot tell) is left as it is. -/
def liftLoops (P : Program) (roots : List DefId) : Program := Id.run do
  let mut extra : Std.HashMap DefId DefDecl := {}
  let mut seen : Std.HashSet DefId := {}
  let mut todo : Array DefId := roots.toArray
  let mut i := 0
  for _ in [0:4000000] do
    if i ≥ todo.size then break
    let d := todo[i]?.getD ""
    i := i + 1
    if seen.contains d then continue
    seen := seen.insert d
    let some dd := (withDefs P extra).def? d | continue
    let (ts, body) := chain 64 dd.body
    let st : LS := { owner := d, params := dd.params, extra }
    match (liftIn P 100000 (chainCtx ts []) body).run st with
    | .ok (body', st') =>
      if st'.lifted.isEmpty then
        todo := todo ++ refsOf 100000 dd.body #[]
      else
        let nb := underChain ts.length dd.body body'
        extra := st'.extra.insert d { dd with body := nb }
        todo := todo ++ refsOf 100000 nb #[] ++ st'.lifted
    | .error _ => todo := todo ++ refsOf 100000 dd.body #[]
  return if extra.isEmpty then P else withDefs P extra

/-! ## The check -/

/-- The call depth above which a definition checks the stack at entry (`call.stack`, `docs/design/app-runtime.md` 7.2). -/
def stackDepth : Nat := 256

/-- What the lowering needs from the check: the tail-only components and the bounded ones with their bound. -/
structure Plan where
  tailOnly : List (List String) := []
  bounded : List (List String × Nat) := []
  /-- the definitions whose longest call depth from a root (cycles contracted) is above `stackDepth` -/
  deep : List String := []

/-- The result: refusals (one line each, in `noema-emit-app`'s form) and the plan. -/
structure Result where
  refusals : List String
  plan : Plan
  nodes : Nat
  edges : Nat

/-- The shortest path from a root to every node reached (parents by breadth-first search). -/
def parents (roots : List String) (adj : Std.HashMap String (Array String)) : Std.HashMap String String := Id.run do
  let mut par : Std.HashMap String String := {}
  let mut seen : Std.HashSet String := {}
  let mut q : Array String := #[]
  for r in roots do
    if !seen.contains r then seen := seen.insert r; q := q.push r
  let mut i := 0
  for _ in [0:4000000] do
    if i ≥ q.size then break
    let v := q[i]?.getD ""
    i := i + 1
    for w in adj.getD v #[] do
      if !seen.contains w then
        seen := seen.insert w; par := par.insert w v; q := q.push w
  return par

def pathText (owner : Std.HashMap String String) (par : Std.HashMap String String) (n : String) : String := Id.run do
  let mut out : List String := []
  let mut cur := n
  for _ in [0:10000] do
    let d := owner.getD cur cur
    if out.head? != some d then out := d :: out
    match par.get? cur with
    | some p => cur := p
    | none => break
  return " -> ".intercalate out

/-- Check an application's exports: `exports` pairs a definition with its export name; `boundOf d` is the depth a
`bounded(depth(N))` note of `d` declares. -/
def check (P : Program) (exports : List (DefId × String)) (boundOf : DefId → Option Nat) : Result := Id.run do
  let roots := exports.map (·.1)
  let noAbort := (exports.filter fun (_, n) => n != "job").map (·.1)
  -- the lowering lifts the same local tail loops (`liftLoops`), so the plan names its definitions
  let P := liftLoops P roots
  let st := walkAll P roots
  let es := withCha st roots
  let mut adj : Std.HashMap String (Array String) := {}
  let mut nodes : Array String := #[]
  let mut seenN : Std.HashSet String := {}
  for e in es do
    adj := adj.insert e.src ((adj.getD e.src #[]).push e.dst)
    for x in [e.src, e.dst] do
      if !seenN.contains x then seenN := seenN.insert x; nodes := nodes.push x
  for r in roots do
    if !seenN.contains r then seenN := seenN.insert r; nodes := nodes.push r
  -- reachability and the paths shown use the edges without the calls of function values: every candidate is reached
  -- through its own `value` or `create` edge, so they reach the same nodes, and the path names the real route
  let mut direct : Std.HashMap String (Array String) := {}
  for e in st.edges do
    direct := direct.insert e.src ((direct.getD e.src #[]).push e.dst)
  let owner := st.owner
  let mut out : Array String := st.problems
  -- aborts reachable from the roots that may not fail
  let par := parents noAbort direct
  let reach (n : String) : Bool := noAbort.contains n || par.contains n
  let mut reported : Std.HashSet String := {}
  for (n, m) in st.fails do
    if reach n then
      let d := owner.getD n n
      let key := d ++ "\x00" ++ m
      if reported.contains key then continue
      reported := reported.insert key
      let what := if m.startsWith "hole:" then "a hole" else if m.startsWith "refused:" then "a refused body" else "fail"
      out := out.push s!"totality.abort: def {d}: {what} \"{m}\" is reachable from {pathText owner par n}"
  -- recursion
  let mut plan : Plan := {}
  let comps := sccs nodes adj
  let allPar := parents roots direct
  -- the edges inside each component, in one pass
  let mut compOf : Std.HashMap String Nat := {}
  for k in [0:comps.size] do
    for m in comps[k]?.getD #[] do compOf := compOf.insert m k
  let mut intraOf : Array (Array Edge) := Array.replicate comps.size #[]
  let mut crossOf : Array (Array Nat) := Array.replicate comps.size #[]
  for e in es do
    match compOf.get? e.src, compOf.get? e.dst with
    | some a, some b => if a == b then intraOf := intraOf.modify a (·.push e) else crossOf := crossOf.modify a (·.push b)
    | _, _ => pure ()
  -- the longest call depth of each component from a root: Tarjan gives the components callees first, so the callers
  -- come first in reverse
  let mut depth : Array (Option Nat) := Array.replicate comps.size none
  for r in roots do
    if let some k := compOf.get? r then depth := depth.modify k fun _ => some 0
  for k' in [0:comps.size] do
    let k := comps.size - 1 - k'
    let some dk := depth[k]?.getD none | continue
    for c in crossOf[k]?.getD #[] do
      let cur := depth[c]?.getD none
      if cur.getD 0 < dk + 1 || cur.isNone then depth := depth.modify c fun _ => some (max (cur.getD 0) (dk + 1))
  let mut deep : Array String := #[]
  for k in [0:comps.size] do
    if (depth[k]?.getD none).getD 0 > stackDepth then
      for m in comps[k]?.getD #[] do
        if !isLambda m then deep := deep.push (owner.getD m m)
  plan := { plan with deep := deep.toList.eraseDups }
  -- the instances of one definition (at other types or arguments) repeat its cycle: one refusal per set of definitions
  let mut reportedC : Std.HashSet String := {}
  for k in [0:comps.size] do
    let c := comps[k]?.getD #[]
    let members := c.toList
    let intra := intraOf[k]?.getD #[]
    if intra.isEmpty then continue
    let defs := (members.map fun m => owner.getD m m).eraseDups
    let cycleKey := "\x00".intercalate (defs.toArray.qsort (· < ·)).toList
    let isConst (m : String) : Bool := !isLambda m && (st.arity.getD m 0) == 0
    -- the lowering turns a cycle of saturated tail calls into a loop; a cycle through a local function, a value or a
    -- non-tail call needs a declared bound
    -- a cycle of several definitions is lowered to one merged loop (`Kernel.mergedBody`) when its members are
    -- monomorphic (one instance each)
    let tailOnly := intra.all (fun e => e.kind == .call true) && !members.any isConst &&
      members.all (!isLambda ·) && (defs.length == 1 || members.all (fun m => !m.contains '|'))
    if tailOnly then
      plan := { plan with tailOnly := plan.tailOnly ++ [members] }
      continue
    let bounds := defs.map fun d => (d, (boundOf d).orElse fun _ => stdBound d)
    let missing := bounds.filter fun (_, b) => b.isNone
    let tooBig := bounds.filterMap fun (d, b) => match b with
      | some n => if n > maxDepth then some (d, n) else none
      | none => none
    if (!missing.isEmpty || !tooBig.isEmpty || members.any isLambda) then
      if reportedC.contains cycleKey then continue
      reportedC := reportedC.insert cycleKey
    for (d, n) in tooBig do
      out := out.push s!"totality.bound: def {d}: bounded(depth({n})) is above the limit {maxDepth}"
    let lambdas := members.filter isLambda
    if !lambdas.isEmpty then
      let d := owner.getD (lambdas.headD "") ""
      out := out.push (s!"totality.recursion: def {d}: a local function is recursive (in the cycle " ++
        " -> ".intercalate (defs.take 8) ++ s!", reached from {pathText owner allPar (lambdas.headD "")}); write it as a definition")
    else if missing.isEmpty then
      if tooBig.isEmpty then
        let n := (bounds.filterMap (·.2)).foldl min maxDepth
        plan := { plan with bounded := plan.bounded ++ [(members, n)] }
    else
      let bad := (intra.find? fun e => e.kind != .call true).getD (intra[0]?.getD { src := "", dst := "", kind := .cha })
      let cyc := " -> ".intercalate (defs.take 8) ++ (if defs.length > 8 then s!" ... ({defs.length} definitions)" else "")
      let first := owner.getD bad.src bad.src
      out := out.push (s!"totality.recursion: def {first}: {bad.kind.text} of {owner.getD bad.dst bad.dst} in the cycle {cyc}" ++
        s!" (reached from {pathText owner allPar bad.src}); write it as a fold or a tail call, or declare bounded(depth(N)) on " ++
        ", ".intercalate ((missing.map (·.1)).take 8))
  return { refusals := out.toList, plan, nodes := nodes.size, edges := es.size }

/-- The depth of a `bounded(depth(N))` note's text. -/
def parseBound (text : String) : Option Nat :=
  let t := (text.replace " " "").replace "." ""
  if t.startsWith "bounded(depth(" && t.endsWith "))" then
    (String.ofList ((t.toList.drop 14).dropLast.dropLast)).toNat?
  else none

end Codegen.Totality
