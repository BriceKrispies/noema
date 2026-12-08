import PythonPlugin.Translate
/-!
# A Python module to kernel definitions (WG-6551)

The driver over one module: its constants (`consts`), its statements outside functions (each one not covered is a
refusal `module:<class>`), and its functions.  A function becomes a kernel definition when its parameters have declared
types and every construct in it is covered (`Translate`); calls between functions are allowed once the callee is
itself translated, so the function set is found by a fixed point.

The definition of a function `f` in module `m` is named `python.<m>.<f>`, with `m` the path without `.py`, `/` read as
`.` (`python.tools.seed.fee_quote`).  Its type is the curried arrow of its parameter types to its result type; a function
without parameters takes one `unit`, as the kernel convention requires.
-/
namespace PythonPlugin
open Noema

/-- The stated signatures the corpus functions are checked against: (module path, function, parameter types, result
type).  Each one is an input of the agreement run: CPython's values on recorded inputs decide whether the stated
types are right (`Agree`). -/
def signatures : List (String × String × List Ty × Ty) :=
  [("tools/seed.py", "fee_quote", [.int, .int, .int, .int], .int)]

/-- The definition name of a function of a module: `python.` then the module path without `.py` with `/` read as `.`,
then the function name. -/
def defNameOf (module fn : String) : DefId :=
  let stem : String := if module.endsWith ".py" then String.ofList (module.toList.take (module.length - 3)) else module
  "python." ++ ".".intercalate (stem.splitOn "/" ++ [fn])

/-- The result of translating one function. -/
structure FnResult where
  name : String
  line : Nat
  errs : List Refusal
  defn : Option (DefId × DefDecl)
  sig? : Option FnSig

/-- The result of translating one module. -/
structure ModuleResult where
  module : String
  fns : List FnResult
  moduleErrs : List Refusal
  consts : List (String × ConstV)

/-- The constant an expression is, for the rules that inline module constants: a literal, or a dictionary of int
literals. -/
def constOfExpr (e : Expr) : Option ConstV :=
  match e with
  | .mk _ (.dict keys values) =>
    if keys.any Option.isNone || keys.length != values.length then none
    else
      let pairs := (keys.filterMap id).zip values
      let ints := pairs.map fun (k, v) => (intLiteral? k, intLiteral? v)
      if ints.all (fun (a, b) => a.isSome && b.isSome) then
        some (.dict (ints.filterMap fun (a, b) => match a, b with | some x, some y => some (x, y) | _, _ => none))
      else none
  | .mk _ (.constant v) => constOfPVal v
  | .mk _ (.unaryOp .uSub _) => (intLiteral? e).map ConstV.int
  | _ => none

/-- Names assigned at module level by a statement. -/
def assignedNames : StmtK → List String
  | .assign ts _ => ts.filterMap fun t => match t with | .mk _ (.name n _) => some n | _ => none
  | .augAssign (.mk _ (.name n _)) _ _ => [n]
  | _ => []

/-- A function definition's parts, for translation. -/
structure FnDef where
  name : String
  pos : Pos
  args : Arguments
  body : List Stmt
  decorators : List Expr

/-- Translate one function, given the context and its stated signature (if any).  A function with no parameters takes
one `unit` (its parameter type is `unit`, and calls pass `()`). -/
def translateFn (c : TCtx) (module : String) (fd : FnDef) (sig? : Option (List Ty × Ty)) : Tr (DefId × DefDecl) :=
  match fd.args with
  | .mk posonly args vararg kwonly _ kwarg defaults =>
    let ps : List Arg := posonly ++ args
    let names : List String := ps.map fun a => match a with | .mk _ n _ => n
    let shape : List Refusal :=
      (if vararg.isSome then [⟨"param:vararg", fd.pos.line, fd.pos.col⟩] else []) ++
      (if kwonly.isEmpty then [] else [⟨"param:keyword-only", fd.pos.line, fd.pos.col⟩]) ++
      (if kwarg.isSome then [⟨"param:kwarg", fd.pos.line, fd.pos.col⟩] else []) ++
      (if defaults.isEmpty then [] else [⟨"param:default", fd.pos.line, fd.pos.col⟩]) ++
      (if fd.decorators.isEmpty then [] else [⟨"decorator", fd.pos.line, fd.pos.col⟩])
    let arityErrs : List Refusal :=
      match sig? with
      | some (ts, _) => if ts.length == names.length then [] else [⟨"sig:arity", fd.pos.line, fd.pos.col⟩]
      | none => []
    -- the parameters the body sees, with their types (`none` when no signature declares them)
    let (pnames, ptys) : List String × List (Option Ty) :=
      if names.isEmpty then (["%unit"], [some .unit])
      else match sig? with
        | some (ts, _) => (names, ts.map some)
        | none => (names, names.map fun _ => none)
    let ctx := (pnames.zip ptys).foldl (fun (acc : TCtx) (np : String × Option Ty) => acc.push np.1 np.2) c
    -- a block that ends without `return` is reported where the function starts (the block has no position of its own)
    let body0 := trBlock fuelBound ctx fd.body
    let body : Tr TE := { body0 with errs := body0.errs.map fun r =>
      if r.line == 0 then { r with line := fd.pos.line, col := fd.pos.col } else r }
    let known := ptys.all (·.isSome)
    let typeErrs : List Refusal := if known then [] else [⟨"type:unknown-param", fd.pos.line, fd.pos.col⟩]
    match body.val with
    | none => Tr.no (shape ++ arityErrs ++ typeErrs ++ body.errs)
    | some (tr, br) =>
      let ret := match sig? with | some (_, r) => r | none => tr
      let retErrs : List Refusal := if tr == ret then [] else [⟨"return:type", fd.pos.line, fd.pos.col⟩]
      let errs := shape ++ arityErrs ++ typeErrs ++ body.errs ++ retErrs
      if !errs.isEmpty then Tr.no errs
      else
        let typed : List (String × Ty) := (pnames.zip (ptys.map (·.getD .unit)))
        let tys := typed.map (·.2)
        let def' : DefDecl := { params := 0, ty := arrowOf tys ret, body := (fnChain typed ret br) [] }
        ⟨[], some (defNameOf module fd.name, def')⟩

/-- Translate every function of a module.  A function is translated once the functions it calls are, so the set is
found by iterating from the empty set; each round can only add functions. -/
def translateModule (module : String) (m : Module) : ModuleResult :=
  let assigns : List (String × Option Expr) := m.body.foldl (fun acc s => match s with
    | .mk _ k => acc ++ (assignedNames k).map (fun n => (n, match k with
      | .assign [_] v => some v
      | _ => none))) []
  let consts : List (String × ConstV) := assigns.filterMap fun (n, v?) =>
    match v?, assigns.filter (·.1 == n) with
    | some v, [_] => (constOfExpr v).map fun cv => (n, cv)
    | _, _ => none
  let constNames := consts.map (·.1)
  let moduleErrs : List Refusal := m.body.foldl (fun acc s => match s with
    | .mk p k => acc ++ (match k with
      | .functionDef .. | .import_ _ | .importFrom .. | .pass => []
      | .expr (.mk _ (.constant (.str _))) => []
      | .assign [.mk _ (.name n _)] _ =>
        if constNames.contains n then [] else [⟨s!"module:assign-nonconst:{n}", p.line, p.col⟩]
      | other => [⟨"module:" ++ stmtClass other, p.line, p.col⟩])) []
  let fnDefs : List FnDef := m.body.filterMap fun s => match s with
    | .mk p (.functionDef n a b d _) => some { name := n, pos := p, args := a, body := b, decorators := d }
    | _ => none
  let sigOf (n : String) : Option (List Ty × Ty) :=
    (signatures.find? fun (mo, fn, _, _) => mo == module && fn == n).map fun (_, _, ts, r) => (ts, r)
  let rec iter : Nat → List (String × FnSig) → List (String × FnSig)
    | 0, ok => ok
    | k + 1, ok =>
      let c : TCtx := { locals := [], consts := consts, fns := ok }
      let next : List (String × FnSig) := fnDefs.filterMap fun fd =>
        match (translateFn c module fd (sigOf fd.name)).val, sigOf fd.name with
        | some (id, _), some (ts, r) => some (fd.name, { id := id, params := (if ts.isEmpty then [Ty.unit] else ts), ret := r })
        | _, _ => none
      if next.length == ok.length then ok else iter k next
  let okFns := iter (fnDefs.length + 1) []
  let c : TCtx := { locals := [], consts := consts, fns := okFns }
  let fns : List FnResult := fnDefs.map fun fd =>
    let r := translateFn c module fd (sigOf fd.name)
    { name := fd.name, line := fd.pos.line, errs := r.errs.eraseDups, defn := r.val,
      sig? := (okFns.find? (·.1 == fd.name)).map (·.2) }
  { module, fns, moduleErrs := moduleErrs.eraseDups, consts }

end PythonPlugin
