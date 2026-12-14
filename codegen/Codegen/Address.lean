import Codegen.Totality
/-!
# `Codegen.Address`: the build refusals of semantic element addressing (WG-6968, `docs/design/ui-addressing.md` 5.1)

Every interactive `std.ui` node carries a `std.ui.At` whose `Name` is a literal of the name grammar.  The checks here
walk the kernel terms of an application's definitions (every definition reachable from the exports that is not
`std.*`) and refuse:

* `address.name-literal`: a `std.ui.Name` built from anything but a string literal (`Name.Mk(S)` or
  `std.ui.name(S)` with `S` not a literal, or `std.ui.name` used as a value);
* `address.name-form`: a name literal that is not lower-case ASCII kebab of 1 to 48 characters (`a..z` first, then
  `a..z`, digits and `-`);
* `address.missing`: the empty name literal;
* `address.sibling-duplicate`: two elements of one array literal (an `arrPush` chain on `arrEmpty`) whose addresses
  are visible in the source and equal: the same literal name and `NoKey`;
* `address.repeat-unkeyed`: an `At(name, NoKey, ..)` (or a menu `Name`) built once per element of a repeated
  construction (`std.array.tabulate`, `arrMap`, `arrFold`) that is neither inside the children of a node with a key
  built in the same iteration, nor in a branch guarded by an equality of the element index itself with a constant.

The repeat check follows the body into non-recursive definitions of the application, carrying which parameters are
the index and which arguments hold addresses built at the call site (so an `At` built by the caller and placed by a
helper inside a keyed row is not refused).  Where it cannot follow (a recursion, a function value, a value taken
apart by `case` of unknown type, a standard-library function other than the array builders), it does not refuse:
the check has no false positives on the patterns it accepts, and it is incomplete; the host refuses a duplicate in
the frame (`refused:ui.address.duplicate`).
-/
namespace Codegen.Address

open Noema

/-- The type ids the checks read. -/
def nameT : String := "std.ui.Name"
def atT : String := "std.ui.At"
def keyT : String := "std.ui.Key"
/-- The types whose constructors carry an address (an `At` or a `Name` field). -/
def addressed : List String := ["std.ui.Node", "std.ui.MenuItem", "std.ui.Menu"]

def isStd (d : String) : Bool := d.startsWith "std."

/-- The name grammar: lower-case ASCII kebab, 1 to 48 characters, a letter first. -/
def nameOk (s : String) : Bool :=
  let cs := s.toList
  match cs with
  | [] => false
  | c :: _ => cs.length ≤ 48 && c.isLower && cs.all fun c => c.isLower || c.isDigit || c == '-'

/-- A `std.ui.Name` built by this expression: `some (some s)` from the literal `s`, `some none` from anything else,
`none` when the expression does not build a name. -/
def nameOf : Expr → Option (Option String)
  | .con t _ 0 [a] => if t == nameT then some (match a with | .lit (.str s) => some s | _ => none) else none
  | .app (.ref d _) a => if d == "std.ui.name" then some (match a with | .lit (.str s) => some s | _ => none) else none
  | _ => none

/-- Whether a key expression is statically `NoKey`. -/
def noKey : Expr → Bool
  | .con t _ 0 [] => t == keyT
  | _ => false

/-- The address field of a constructor of an addressed type: its index, and whether it is an `At` (else a `Name`). -/
def addrField (P : Program) (t : String) (k : Nat) : Option (Nat × Bool) :=
  if !addressed.contains t then none else
  match P.type? t with
  | none => none
  | some td => match td.ctors[k]? with
    | none => none
    | some c => (c.fields.zip (List.range c.fields.length)).findSome? fun (f, i) =>
        match f with
        | .adt n [] => if n == atT then some (i, true) else if n == nameT then some (i, false) else none
        | _ => none

/-- The literal name of a name expression, `?` when it is not a literal. -/
def litName (e : Expr) : String :=
  match nameOf e with
  | some (some s) => s
  | _ => "?"

/-- The address an element of an array literal shows in the source: the literal name of an `At` with `NoKey` (or of a
`Name` field), when there is one. -/
def staticName (P : Program) : Expr → Option String
  | .con t _ k args =>
    match addrField P t k with
    | some (i, true) => match args[i]? with
      | some (.con a _ 0 (n :: key :: _)) =>
        if a == atT && noKey key then (match nameOf n with | some (some s) => some s | _ => none) else none
      | _ => none
    | some (i, false) => (args[i]?).bind fun n => match nameOf n with | some (some s) => some s | _ => none
    | none => none
  | _ => none

/-- The elements of an array literal: a chain of `arrPush` on `arrEmpty`. -/
def elems : Nat → Expr → Option (List Expr)
  | 0, _ => none
  | f + 1, .prim (.arrPush _) [a, x] => (elems f a).map (· ++ [x])
  | _ + 1, .prim (.arrEmpty _) [] => some []
  | _, _ => none

/-! ## The repeat walk -/

/-- An address built in a repeated body: the definition that builds it, the literal name, and whether it was built
in a branch that runs once (guarded by the index equal to a constant). -/
structure AtD where
  def_ : String
  name : String
  once : Bool

structure RS where
  refusals : Array (String × String × String) := #[]
  slots : Array (Array AtD) := #[]

abbrev RM := StateM RS

/-- Where a value ends up: in the repeated result (`exempt` inside a keyed node's children), held for a variable or
an argument (`defer`), or somewhere the walk cannot follow (`lost`). -/
inductive Pos where
  | final (exempt : Bool)
  | defer (slot : Nat)
  | lost

structure Env where
  P : Program
  /-- the definition holding the repeated construction, and its name (`array.tabulate`) -/
  site : String
  rep : String
  /-- the definition being walked -/
  cur : String
  /-- binder depth: a variable `i` is level `depth - 1 - i` -/
  depth : Nat
  /-- the types of the variables, innermost first -/
  Γ : List Ty
  /-- the levels of the element index -/
  idx : List Nat
  /-- the levels whose values hold addresses built elsewhere: level, slot -/
  pay : List (Nat × Nat)
  stack : List String
  once : Bool

def newSlot : RM Nat := modify (fun s => { s with slots := s.slots.push #[] }) *> (do pure ((← get).slots.size - 1))

def deliver (env : Env) (pos : Pos) (d : AtD) : RM Unit :=
  match pos with
  | .lost => pure ()
  | .defer s => modify fun st => { st with slots := st.slots.modify s (·.push d) }
  | .final exempt =>
    if exempt || d.once then pure () else
    let where_ := if d.def_ == env.site then "" else s!" in {env.site}"
    let msg := s!"def {d.def_}: At(name(\"{d.name}\"), NoKey, ..) is built once per element of {env.rep}{where_}; put it inside a keyed node or give it a key"
    modify fun st => { st with refusals := st.refusals.push (d.def_, d.name, msg) }

/-- Whether `c` compares the element index itself with a constant for equality. -/
def guardOnce (env : Env) (c : Expr) : Bool :=
  let isIdx : Expr → Bool := fun
    | .var i => i < env.depth && env.idx.contains (env.depth - 1 - i)
    | _ => false
  let isLit : Expr → Bool := fun | .lit _ => true | _ => false
  match c with
  | .prim .intEq [a, b] | .prim (.iCmp .eq _) [a, b] | .prim .u64Eq [a, b] =>
    (isIdx a && isLit b) || (isLit a && isIdx b)
  | _ => false

/-- The level of a variable. -/
def levelOf (env : Env) (i : Nat) : Option Nat := if i < env.depth then some (env.depth - 1 - i) else none

/-- The longest chain of definitions followed from one repeated construction. -/
def maxFollow : Nat := 16

mutual
/-- Walk an expression of a repeated body whose value ends up at `pos`. -/
def walk : Nat → Env → Pos → Expr → RM Unit
  | 0, _, _, _ => pure ()
  | f + 1, env, pos, e =>
    match e with
    | .var i => do
      match levelOf env i with
      | none => pure ()
      | some l => match env.pay.find? (·.1 == l) with
        | none => pure ()
        | some (_, s) => do
          let ds := (← get).slots[s]?.getD #[]
          for d in ds do deliver env pos { d with once := d.once || env.once }
    | .lit _ | .ref _ _ | .fail _ _ => pure ()
    | .con t _ k args =>
      if t == atT && k == 0 then
        match args with
        | n :: key :: _ => if noKey key then deliver env pos ⟨env.cur, litName n, env.once⟩ else pure ()
        | _ => pure ()
      else
        match addrField env.P t k with
        | some (i, isAt) => do
          let keyed := isAt && (match args[i]? with
            | some (.con a _ 0 (_ :: key :: _)) => !(a == atT && noKey key)
            | _ => true)
          if !isAt then deliver env pos ⟨env.cur, litName (args[i]?.getD (.lit .unit)), env.once⟩
          for (a, j) in args.zip (List.range args.length) do
            if j == i then walk f env (if isAt then pos else .lost) a
            else walk f env (if keyed then .final true else pos) a
        | none => for a in args do walk f env pos a
    | .prim p args =>
      match p with
      | .arrPush _ | .arrEmpty _ | .arrSlice _ | .arrMap _ _ | .arrMapK _ _ | .arrFold _ _ | .arrFoldK _ _ =>
        for a in args do walk f env pos a
      | _ => for a in args do walk f env .lost a
    | .ite c t e' => do
      walk f env .lost c
      walk f (if guardOnce env c then { env with once := true } else env) pos t
      walk f env pos e'
    | .fn dom eff cod b =>
      walk f { env with depth := env.depth + 2, Γ := dom :: .arrow dom eff cod :: env.Γ } pos b
    | .letE v b => do
      let s ← newSlot
      walk f env (.defer s) v
      let vt := (Codegen.Totality.tyOf 64 env.P env.Γ v).getD .unit
      walk f { env with depth := env.depth + 1, Γ := vt :: env.Γ, pay := (env.depth, s) :: env.pay } pos b
    | .case s alts => do
      walk f env .lost s
      match Codegen.Totality.tyOf 64 env.P env.Γ s with
      | some (.adt tn targs) =>
        match env.P.type? tn with
        | some td =>
          for (a, k) in alts.zip (List.range alts.length) do
            let fs := ((td.ctors[k]?).map (·.inst targs)).getD []
            walk f { env with depth := env.depth + fs.length, Γ := fs.reverse ++ env.Γ } pos a
        | none => pure ()
      | _ => pure ()
    | .perform _ a => walk f env .lost a
    | .app _ _ =>
      let (h, args) := Codegen.Totality.spine 256 e
      match h with
      | .ref d _ =>
        if d == "std.array.concat" || d == "std.array.tabulate" then for a in args do walk f env pos a
        else if isStd d then for a in args do walk f env .lost a
        else call f env pos d args []
      | _ => for a in args do walk f env .lost a

/-- A call of the application's definition `d` with `args`, plus the parameters at `extraIdx` (positions after the
arguments) that are the element index. -/
def call : Nat → Env → Pos → String → List Expr → List Nat → RM Unit
  | 0, _, _, _, _, _ => pure ()
  | f + 1, env, pos, d, args, extraIdx =>
    match env.P.def? d with
    | none => for a in args do walk f env .lost a
    | some dd => do
      let (ps, body) := Codegen.Totality.chain 64 dd.body
      let arity := ps.length
      let given := args.length + extraIdx.length
      if env.stack.contains d || env.stack.length ≥ maxFollow || given != arity then
        for a in args do walk f env .lost a
      else
        -- each argument's addresses are held for its parameter; under the chain of `fn`s the parameter `j` is the
        -- level `2 j + 1` (each `fn` binds its self variable, then its parameter)
        let mut pay : List (Nat × Nat) := []
        let mut idx : List Nat := extraIdx.map (2 * · + 1)
        for (a, j) in args.zip (List.range args.length) do
          let s ← newSlot
          walk f env (.defer s) a
          pay := (2 * j + 1, s) :: pay
          match a with
          | .var i => match levelOf env i with
            | some l => if env.idx.contains l then idx := (2 * j + 1) :: idx else pure ()
            | none => pure ()
          | _ => pure ()
        let Γ := ps.reverse.flatMap fun t => match t with
          | .arrow dom _ _ => [dom, t]
          | _ => [t, t]
        walk f { env with cur := d, depth := 2 * arity, Γ := Γ, idx := idx, pay := pay, stack := d :: env.stack } pos body
end

/-- Walk the function of a repeated construction: a `fn` whose parameter is the element (the index when `isIdx`), or
a definition partly applied. -/
def repeatFn (fuel : Nat) (env : Env) (fnE : Expr) (isIdx : Bool) : RM Unit :=
  match fnE with
  | .fn dom eff cod b =>
    walk fuel { env with depth := env.depth + 2, Γ := dom :: .arrow dom eff cod :: env.Γ,
                         idx := if isIdx then (env.depth + 1) :: env.idx else env.idx } (.final false) b
  | _ =>
    let (h, args) := Codegen.Totality.spine 256 fnE
    match h with
    | .ref d _ => if isStd d then pure () else call fuel env (.final false) d args (if isIdx then [args.length] else [])
    | _ => pure ()

/-! ## The scan of one definition -/

structure SS where
  refusals : Array String := #[]
  repeats : Array (String × String × String) := #[]

/-- Scan an expression of definition `d`: names, array literals and repeated constructions. -/
def scan : Nat → Program → String → Nat → List Ty → Expr → StateM SS Unit
  | 0, _, _, _, _, _ => pure ()
  | f + 1, P, d, depth, Γ, e => do
    let refuse (code msg : String) : StateM SS Unit :=
      modify fun s => { s with refusals := s.refusals.push s!"REFUSED ({code}): def {d}: {msg}" }
    let rec' := scan f P d depth Γ
    -- a name
    match nameOf e with
    | some (some s) =>
      if s.isEmpty then refuse "address.missing" "a node's name is the empty literal; give it a name"
      else if !nameOk s then
        refuse "address.name-form" s!"name(\"{s}\") is not a name (lower-case a..z first, then a..z, 0..9 and -, at most 48 characters)"
      else pure ()
    | some none => do
      refuse "address.name-literal" "a std.ui.Name is built from something other than a string literal; give each node its own literal name, or key one name: At(name(\"tool\"), KeyText(T), ..)"
      match e with
      | .con _ _ _ args => for a in args do rec' a
      | .app _ a => rec' a
      | _ => pure ()
    | none =>
    match e with
    | .ref r _ =>
      if r == "std.ui.name" then refuse "address.name-literal" "std.ui.name is used as a value; names are literals" else pure ()
    | .var _ | .lit _ | .fail _ _ => pure ()
    | .fn dom eff cod b => scan f P d (depth + 2) (dom :: .arrow dom eff cod :: Γ) b
    | .letE v b => do
      rec' v
      scan f P d (depth + 1) ((Codegen.Totality.tyOf 64 P Γ v).getD .unit :: Γ) b
    | .case s alts => do
      rec' s
      match Codegen.Totality.tyOf 64 P Γ s with
      | some (.adt tn targs) =>
        match P.type? tn with
        | some td =>
          for (a, k) in alts.zip (List.range alts.length) do
            let fs := ((td.ctors[k]?).map (·.inst targs)).getD []
            scan f P d (depth + fs.length) (fs.reverse ++ Γ) a
        | none => pure ()
      | _ => pure ()
    | .ite c t e' => do rec' c; rec' t; rec' e'
    | .perform _ a => rec' a
    | .con _ _ _ args => for a in args do rec' a
    | .prim p args => do
      match p, elems 100000 e with
      | .arrPush _, some xs =>
        let names := xs.filterMap (staticName P)
        let dups := names.filter fun n => (names.filter (· == n)).length > 1
        for n in dups.eraseDups do
          refuse "address.sibling-duplicate" s!"two nodes of one array are named \"{n}\" with NoKey; give them different names or keys"
        for x in xs do rec' x
      | .arrMap _ _, _ =>
        match args with
        | [xs, fnE] =>
          let isIdx := match Codegen.Totality.spine 8 xs with | (.ref "std.array.range" _, _) => true | _ => false
          modify fun s => { s with repeats := s.repeats.push (d, "array.map", toString depth) }
          let env : Env := { P, site := d, rep := "array.map", cur := d, depth, Γ, idx := [], pay := [], stack := [d], once := false }
          let r := (repeatFn f env fnE isIdx).run {}
          for (_, _, m) in r.2.refusals do
            modify fun s => { s with refusals := s.refusals.push s!"REFUSED (address.repeat-unkeyed): {m}" }
          for a in args do rec' a
        | _ => for a in args do rec' a
      | .arrFold _ _, _ =>
        match args with
        | [xs, init, fnE] =>
          let env : Env := { P, site := d, rep := "array.fold", cur := d, depth, Γ, idx := [], pay := [], stack := [d], once := false }
          let r := (repeatFn f env fnE false).run {}
          for (_, _, m) in r.2.refusals do
            modify fun s => { s with refusals := s.refusals.push s!"REFUSED (address.repeat-unkeyed): {m}" }
          rec' xs; rec' init; rec' fnE
        | _ => for a in args do rec' a
      | _, _ => for a in args do rec' a
    | .app _ _ =>
      let (h, args) := Codegen.Totality.spine 256 e
      match h, args with
      | .ref "std.array.tabulate" _, [n, fnE] => do
        let env : Env := { P, site := d, rep := "array.tabulate", cur := d, depth, Γ, idx := [], pay := [], stack := [d], once := false }
        let r := (repeatFn f env fnE true).run {}
        for (_, _, m) in r.2.refusals do
          modify fun s => { s with refusals := s.refusals.push s!"REFUSED (address.repeat-unkeyed): {m}" }
        rec' n; rec' fnE
      | _, _ => do
        rec' h
        for a in args do rec' a

/-! ## The check -/

/-- The definitions of the application reachable from `roots` (not `std.*`), in the order first reached. -/
def reachable (P : Program) (roots : List String) : List String := Id.run do
  let rec refs : Nat → Expr → List String
    | 0, _ => []
    | f + 1, e => match e with
      | .ref d _ => [d]
      | .fn _ _ _ b => refs f b
      | .app g a => refs f g ++ refs f a
      | .letE v b => refs f v ++ refs f b
      | .con _ _ _ as => as.flatMap (refs f)
      | .case s as => refs f s ++ as.flatMap (refs f)
      | .prim _ as => as.flatMap (refs f)
      | .ite c t e => refs f c ++ refs f t ++ refs f e
      | .perform _ a => refs f a
      | _ => []
  let mut seen : List String := []
  let mut todo := roots
  for _ in [0:100000] do
    match todo with
    | [] => break
    | d :: rest =>
      todo := rest
      if seen.contains d || isStd d then continue
      match P.def? d with
      | none => continue
      | some dd =>
        seen := seen ++ [d]
        todo := todo ++ (refs 100000 dd.body).filter (fun r => !seen.contains r && !isStd r)
  return seen

/-- Every refusal of the address checks over the definitions reachable from the exports, one line each, without
repeats. -/
def check (P : Program) (exports : List (DefId × String)) : List String :=
  let defs := reachable P (exports.map (·.1))
  let out := defs.foldl (fun acc d =>
    match P.def? d with
    | none => acc
    | some dd => acc ++ ((scan 100000 P d 0 [] dd.body).run {}).2.refusals.toList) []
  out.eraseDups

end Codegen.Address
