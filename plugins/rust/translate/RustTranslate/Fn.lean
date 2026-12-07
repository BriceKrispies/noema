import RustTranslate.Body
/-!
# Statements, terminators and whole bodies (WG-6441)

See `RustTranslate.Body` for the shape of the output.  This module has the liveness analysis that decides each block's
parameters, the rules for the terminators (the call rules included), and the assembly of a body into definitions.
-/
namespace RustTranslate
open RustMir Noema

/-! ## Liveness -/

def placeReads (p : Place) : List Nat :=
  p.loc :: p.projs.filterMap fun | .index l => some l | _ => none

def opReads : Operand → List Nat
  | .copy p | .move p => placeReads p
  | _ => []

def rvReads : Rvalue → List Nat
  | .use o | .repeat_ o _ | .cast _ o _ | .unary _ o | .wrapUnsafeBinder o _ => opReads o
  | .ref _ p | .rawPtr _ p | .discriminant p | .copyForDeref p => placeReads p
  | .binary _ a b => opReads a ++ opReads b
  | .aggregate _ os => os.flatMap opReads
  | .threadLocalRef _ => []

def msgReads : AssertMsg → List Nat
  | .boundsCheck a b | .overflow _ a b | .misalignedPointer a b => opReads a ++ opReads b
  | .overflowNeg a | .divisionByZero a | .remainderByZero a | .invalidEnumConstruction a => opReads a
  | _ => []

def setBit (n i : Nat) : Nat := n ||| (1 <<< i)
def clearBit (n i : Nat) : Nat := if n.testBit i then n - (1 <<< i) else n
def bitsToList (n count : Nat) : List Nat := (List.range count).filter n.testBit

/-- Live set before a statement given the set after it. -/
def stmtLive (s : StmtKind) (after : Nat) : Nat :=
  match s with
  | .assign p rv =>
    let a := if p.projs.isEmpty then clearBit after p.loc else after
    let wr := if p.projs.isEmpty then [] else placeReads p
    (wr ++ rvReads rv).foldl setBit a
  | .setDiscriminant p _ => (placeReads p).foldl setBit after
  | .copyNonoverlapping a b c => (opReads a ++ opReads b ++ opReads c).foldl setBit after
  | _ => after

def termSuccs : TermKind → List Nat
  | .goto b => [b]
  | .switchInt _ ts o => ts.map (·.2) ++ [o]
  | .drop _ t _ _ => [t]
  | .call _ _ _ (some t) _ _ _ => [t]
  | .assert _ _ _ t _ => [t]
  | .falseEdge r _ => [r]
  | .falseUnwind r _ => [r]
  | .inlineAsm _ ts _ => ts
  | _ => []

def termLive (t : TermKind) (after : Nat) : Nat :=
  match t with
  | .switchInt o _ _ => (opReads o).foldl setBit after
  | .call f args dest _ _ _ _ =>
    let a := if dest.projs.isEmpty then clearBit after dest.loc else after
    let wr := if dest.projs.isEmpty then [] else placeReads dest
    (wr ++ opReads f ++ args.flatMap opReads).foldl setBit a
  | .assert c _ m _ _ => (opReads c ++ msgReads m).foldl setBit after
  | .return_ => setBit after 0
  | _ => after

/-- Blocks reachable from block 0 along normal edges (unwind edges and imaginary edges are not followed). -/
def reachable (bs : Array RustMir.Block) : Array Bool := Id.run do
  let mut seen : Array Bool := Array.replicate bs.size false
  let mut work : List Nat := [0]
  for _ in [0:bs.size + 1] do
    match work with
    | [] => break
    | b :: rest =>
      work := rest
      if b < bs.size && !(seen.getD b true) then
        seen := seen.set! b true
        match bs[b]? with
        | some blk => work := termSuccs blk.term.kind ++ work
        | none => pure ()
  return seen

/-- Locals live on entry to each block (a bit set per block), by iteration to the fixed point. -/
def liveIn (bs : Array RustMir.Block) : Option (Array Nat) := Id.run do
  let mut live : Array Nat := Array.replicate bs.size 0
  for _ in [0:bs.size + 2] do
    let mut changed := false
    for b in (List.range bs.size).reverse do
      match bs[b]? with
      | none => pure ()
      | some blk =>
        let out := (termSuccs blk.term.kind).foldl (fun a s => a ||| live.getD s 0) 0
        let l0 := termLive blk.term.kind out
        let l := blk.stmts.foldr (fun s acc => stmtLive s.kind acc) l0
        if l != live.getD b 0 then
          live := live.set! b l
          changed := true
    if !changed then return some live
  return none

/-! ## Rules for terminators -/

def bbName (x : BCtx) (b : Nat) : String := "rust." ++ x.path ++ "::bb" ++ toString b

/-- The type of a local as the translated code holds it: a closure body's environment is the tuple of the captures. -/
def localTy (x : BCtx) (l : Nat) : Tr NTy := do
  let lc ← (x.locals[l]?).elim (refuse "item:local-type" s!"local {l}") pure
  if x.isClosure && l == 1 then
    let rec strip : Nat → Nat → Option Nat
      | 0, t => some t
      | n + 1, t => match x.ty? t with | some (.ref _ e) => strip n e | _ => some t
    match (strip 2 lc.ty).bind x.ty? with
    | some (.closure _ a) =>
      match closureUpvars? x.t a with
      | some us => do pure (NTy.tuple (← tysTr x.t 64 us))
      | none => refuse "item:closure-kind"
    | _ => refuse "item:closure-kind"
  else x.tyOf lc.ty

def jump (x : BCtx) (live : Array Nat) (b : Nat) : Tr B := do
  let ls := bitsToList (live.getD b 0) x.locals.size
  let tys ← ls.mapM (localTy x)
  let arg : B :=
    match ls with
    | [] => B.lit (.lit .unit)
    | [l] => B.var l
    | _ => B.con (tupleName ls.length) tys 0 (ls.map B.var)
  pure (B.app (B.ref (bbName x b) (tvarsOf x.nTparams)) arg)

def assertText : AssertMsg → String
  | .boundsCheck _ _ => "index out of bounds"
  | .overflow op _ _ =>
    "attempt to " ++ (match op.val with
      | 0 => "add" | 1 => "subtract" | 2 => "multiply" | 3 => "divide" | 4 => "calculate the remainder"
      | 5 => "shift left" | 6 => "shift right" | _ => "compute") ++ " with overflow"
  | .overflowNeg _ => "attempt to negate with overflow"
  | .divisionByZero _ => "attempt to divide by zero"
  | .remainderByZero _ => "attempt to calculate the remainder with a divisor of zero"
  | .resumedAfterReturn => "coroutine resumed after completion"
  | .resumedAfterPanic => "coroutine resumed after panicking"
  | .resumedAfterDrop => "coroutine resumed after being dropped"
  | .misalignedPointer _ _ => "misaligned pointer dereference"
  | .nullPointerDereference => "null pointer dereference"
  | .invalidEnumConstruction _ => "trying to construct an enum from an invalid value"

/-- A type that runs user code when dropped (`Drop` impls) somewhere in its structure. -/
def needsDrop (x : BCtx) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, ty =>
    let args := fun (l : List GArg) => l.any fun a => match a with | .ty t => needsDrop x fuel t | _ => false
    match x.ty? ty with
    | some (.adt d a) =>
      match x.t.cv.def? d with
      | some di =>
        (x.t.w.dropAdts.contains di.path) || args a ||
        ((di.cls == 0 || di.cls == 1) &&
          match x.t.w.adt.get? di.path with
          | some l =>
            match (x.t.w.crates[l.crate]?).bind (fun cv => (cv.adts[l.idx]?).map (fun ad => (cv, ad))) with
            | some (cv, ad) =>
              ad.variants.any fun v => v.fields.any fun f => needsDrop { x with t := { x.t with cv := cv } } fuel f.ty
            | none => false
          | none => false)
      | none => false
    | some (.tuple ts) => ts.any (needsDrop x fuel)
    | some (.array e _) | some (.slice e) => needsDrop x fuel e
    | some (.closure _ a) => args a
    | _ => false

def switchTest (x : BCtx) (ty : Nat) (n : Nat) (v : Nat) : Tr B :=
  match x.ty? ty with
  | some .bool => pure (B.prim .boolEq [B.var n, B.lit (.lit (.bool (v != 0)))])
  | some .char =>
    if h : v.isValidChar then pure (B.prim (.charCmp .eq) [B.var n, B.lit (.lit (.char (Char.ofNatAux v h)))])
    else refuse "const:bad-char"
  | some t =>
    match intWidth? t with
    | some w => pure (B.prim (.iCmp .eq w) [B.var n, B.lit (IntRules.lit w v)])
    | none => refuse "term:switch-type"
  | none => refuse "type:unbound"

/-- The arguments of a call, as a curried application (a call with no arguments applies to `unit`). -/
def applyArgs (f : B) (args : List B) : B :=
  match args with
  | [] => B.app f (B.lit (.lit .unit))
  | _ => B.appN f args



/-- The type arguments of a call are all Freeze where they are concrete (the Freeze rule, see `Ty.lean`). -/
def freezeArgs (x : BCtx) (args : List GArg) : Bool :=
  args.all fun a => match a with | .ty t => freeTy x.t 64 t | _ => true

/-- The untupled argument count of a closure-like callee type. -/
def calleeArity (x : BCtx) (fty : Nat) : Option Nat :=
  match x.ty? fty with
  | some (.closure _ a) => (closureSig? x.t a).map (·.1.length)
  | some (.fnPtr _ _ _ tys) => some (tys.length - 1)
  | _ => none

def callTr (x : BCtx) (func : Operand) (args : List Operand) (res : Resolution) : Tr B := do
  let anyMut ← args.anyM fun o => do pure (isMutRef x.t (← opTy x o))
  if anyMut then refuse "call:mut-reference-argument" else
  match res with
  | .item d targs =>
    let di ← (x.t.cv.def? d).elim (refuse "type:unbound") pure
    match di.cls with
    | 3 => refuse "call:effect-item" di.path
    | 4 => refuse "call:foreign" di.path
    | _ =>
      if di.kind == 16 then refuse "call:unknown-callee" ("constructor " ++ di.path) else
      if !freezeArgs x targs then refuse "call:instantiation-interior-mutable" di.path else
      let ts ← gargsTr x.t 64 targs
      let es ← args.mapM (opTr x)
      let callee : B :=
        match (if di.cls == 2 then instanceName x.t (defName di) targs else none) with
        | some inst => if x.t.instances.contains inst then B.ref inst [] else B.ref (defName di) ts
        | none => B.ref (defName di) ts
      pure (applyArgs callee es)
  | .closure =>
    -- `Fn::call(&f, (a, b))` and the other two: the callee value is the closure, its arguments the tuple
    let fty ← opTy x func
    match x.ty? fty with
    | some (.fnItem _ targs) =>
      match targs.head?, args with
      | some (.ty f), [self, tupled] =>
        match calleeArity x f with
        | some n =>
          let fv ← opTr x self
          let tv ← opTr x tupled
          if n == 0 then pure (applyArgs fv [])
          else pure (B.caseF tv [(n, fun ns => B.appN fv (ns.map B.var))])
        | none => refuse "call:closure-shape" "callee type"
      | _, _ => refuse "call:closure-shape" "arguments"
    | _ => refuse "call:closure-shape" "callee operand"
  | .fnPointer =>
    let f ← opTr x func
    let es ← args.mapM (opTr x)
    pure (applyArgs f es)
  | .generic d _ =>
    refuse "call:generic-unresolved" (((x.t.cv.def? d).map (·.path)).getD "")
  | .virtual_ d _ _ => refuse "call:virtual" (((x.t.cv.def? d).map (·.path)).getD "")
  | .intrinsic d _ => refuse "call:intrinsic" (((x.t.cv.def? d).map (·.path)).getD "")
  | .shim k d _ => refuse "call:shim" s!"{k} {((x.t.cv.def? d).map (·.path)).getD ""}"
  | .unknown => refuse "call:unknown-callee"

def termTr (x : BCtx) (live : Array Nat) (ret : NTy) : TermKind → Tr B
  | .goto b => jump x live b
  | .switchInt d targets other => do
    let ty ← opTy x d
    let e ← opTr x d
    let jo ← jump x live other
    let arms ← targets.mapM fun (v, b) => do
      pure (← switchTest x ty 3000001 v, ← jump x live b)
    pure (B.bind 3000001 e (arms.foldr (fun (c, j) acc => B.ite c j acc) jo))
  | .unwindResume | .unwindTerminate _ => pure (B.fail ret "unwind")
  | .return_ => pure (B.var 0)
  | .unreachable => pure (B.fail ret "entered unreachable code")
  | .drop p target _ _ => do
    let ty ← placeTy x p
    if needsDrop x 6 ty then refuse "term:drop-impl" else jump x live target
  | .call func args dest target _ _ res => do
    let c ← callTr x func args res
    match target with
    | none => pure (B.bind 3000000 c (B.fail ret "a call that does not return returned"))
    | some t => do
      let j ← jump x live t
      let w ← assignW x dest (B.var 3000000)
      pure (B.bind 3000000 c (w j))
  | .tailCall _ _ _ => refuse "term:tail-call"
  | .assert c expected msg target _ => do
    let e ← opTr x c
    let j ← jump x live target
    let cond : B := if expected then e else B.lift1 (fun v => .prim .boolNot [v]) e
    pure (B.ite cond j (B.fail ret (assertText msg)))
  | .yield | .coroutineDrop => refuse "term:coroutine"
  | .falseEdge r _ => jump x live r
  | .falseUnwind r _ => jump x live r
  | .inlineAsm _ _ _ => refuse "term:inline-asm"

def stmtTr (x : BCtx) : StmtKind → Tr (B → B)
  | .assign p rv => do
    let dt ← placeTy x p
    let v ← rvTr x dt rv
    assignW x p v
  | .setDiscriminant _ _ => refuse "stmt:set-discriminant"
  | .copyNonoverlapping _ _ _ => refuse "stmt:copy-nonoverlapping"
  | _ => pure id

/-! ## Bodies -/

structure Out where
  refusals : List Refusal := []
  defs : List (DefId × DefDecl) := []

def collect {α : Type} (rs : List (Tr α)) : List Refusal × List α :=
  rs.foldr (fun r (es, vs) => match r with | .error e => (e :: es, vs) | .ok v => (es, v :: vs)) ([], [])

def blockDef (x : BCtx) (live : Array Nat) (ret : NTy) (b : Nat) : List Refusal × Option (DefId × DefDecl) :=
  match x.blocks[b]? with
  | none => ([], none)
  | some blk =>
    let ls := bitsToList (live.getD b 0) x.locals.size
    let (e1, ws) := collect (blk.stmts.map fun s => stmtTr x s.kind)
    let tm := termTr x live ret blk.term.kind
    let (e2, tms) := collect [tm]
    let (e3, tys) := collect (ls.map (localTy x))
    let errs := e1 ++ e2 ++ e3
    match tms, errs with
    | [t], [] =>
      let inner : B := ws.foldr (fun w acc => w acc) t
      let (dom, body) : NTy × B :=
        match ls, tys with
        | [], _ => (.unit, B.fn .unit ret inner)
        | [l], [ty] => (ty, B.fnNamed l ty ret inner)
        | _, _ =>
          let tup := NTy.tuple tys
          (tup, B.fn tup ret (B.caseOf (B.var 2000000) [(ls, inner)]))
      ([], some (bbName x b, { params := x.nTparams, ty := .arrow dom [] ret, body := B.close body }))
    | _, _ => (errs, none)

/-- Curried function expression over `args` (name, type), with `ret` the final result type. -/
def entryFn (args : List (Nat × NTy)) (ret : NTy) (inner : B) : B :=
  match args with
  | [] => B.fn .unit ret inner
  | _ =>
    let rec go : List (Nat × NTy) → B
      | [] => inner
      | (n, t) :: rest =>
        let cod := curryTy (rest.map (·.2)) ret
        B.fnNamed n t (match rest with | [] => ret | _ => cod) (go rest)
    go args

def isFnKind (k : Nat) : Bool := k == 11 || k == 16 || k == 17 || k == 30
def isConstKind (k : Nat) : Bool := k == 12 || k == 18 || k == 23 || k == 24

/-- Translate one body into its definitions, with every refusal found. -/
def translateBody (t : TCtx) (b : Body) : Out :=
  let path := (t.cv.def? b.def_).map (·.path) |>.getD "<unknown>"
  let k := b.kind.val
  let x : BCtx :=
    { t, body := b, path, nTparams := b.generics.parentCount + b.generics.params.length,
      locals := b.locals.toArray, blocks := b.blocks.toArray, isClosure := k == 30 }
  if !(isFnKind k || isConstKind k) then
    { refusals := [⟨(if k == 14 || k == 15 then "item:static" else "item:coroutine-body" ), path⟩] }
  else
    match (x.locals[0]?).map (·.ty) with
    | none => { refusals := [⟨"item:local-type", path⟩] }
    | some rt =>
      match x.tyOf rt with
      | .error e => { refusals := [e] }
      | .ok ret =>
        match liveIn x.blocks with
        | none => { refusals := [⟨"item:liveness", path⟩] }
        | some live =>
          let seen := reachable x.blocks
          let blocks := (List.range x.blocks.size).filter fun i => seen.getD i false
          let results := blocks.map (blockDef x live ret)
          let errs := results.flatMap (·.1)
          let defs := results.filterMap (·.2)
          let argLocals := (List.range b.argCount).map (· + 1)
          let (e4, atys) := collect (argLocals.map fun l => do pure (l, ← localTy x l))
          let entryArgs := if k == 30 && b.argCount == 1 then atys ++ [(2000002, Noema.Ty.unit)] else atys
          let entryTy := curryTy (entryArgs.map (·.2)) ret
          let allErrs := errs ++ e4
          match allErrs with
          | [] =>
            let first := match jump x live 0 with | .ok j => j | .error _ => B.fail ret "bad entry"
            let body : B := if isConstKind k then first else entryFn entryArgs ret first
            let ty := if isConstKind k then ret else entryTy
            { defs := (defName { kind := k, cls := 0, crate := t.cv.name, path, display := path },
                { params := x.nTparams, ty, body := B.close body }) :: defs }
          | _ => { refusals := allErrs }

end RustTranslate
