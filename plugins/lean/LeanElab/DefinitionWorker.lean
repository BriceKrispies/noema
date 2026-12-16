import LeanElab.BoundedEval
import LeanElab.Index
import NoemaShell.Ingest

/-! Differential checks for a safe, monomorphic Lean definition. No native
implementation of the selected module is loaded. Equality is with its logical
definition, on precisely the supplied inputs. -/
namespace LeanElab.Definition
open Lean Noema
open Noema.Json (J)

private def asExpr (ty : Lean.Expr) (v : Noema.Lit) : Except String Lean.Expr := do
  match v with
  | .int i =>
    if ty.isConstOf ``Nat && i >= 0 then return mkNatLit i.toNat
    if ty.isConstOf ``Int then return toExpr i
  | .bool b => if ty.isConstOf ``Bool then return toExpr b
  | .str s => if ty.isConstOf ``String then return mkStrLit s
  | .unit => if ty.isConstOf ``Unit then return mkConst ``Unit.unit
  | .u8 x => if ty.isConstOf ``UInt8 then return toExpr x
  | .u16 x => if ty.isConstOf ``UInt16 then return toExpr x
  | .u32 x => if ty.isConstOf ``UInt32 then return toExpr x
  | .u64 x => if ty.isConstOf ``UInt64 then return toExpr x
  | .char c => if ty.isConstOf ``Char then return toExpr c
  | _ => pure ()
  throw s!"unsupported or mismatched literal {(Api.encLit v).render} for {ty}"

def compareCall (env : Environment) (d : DefinitionVal) (prog : Program)
    (id : String) (args : List J) : Except String J := do
  let mut ty := d.type
  let mut source := mkConst d.name
  let mut call : Noema.Expr := .ref id []
  for a in args do
    let .forallE _ dom body _ := ty | throw "too many arguments"
    let x ← Api.decLit a
    let arg ← asExpr dom x
    source := mkApp source arg
    ty := body.instantiate1 arg
    call := .app call (.lit x)
  if ty.isForall then throw "too few arguments"
  let some (.lit result) := BoundedEval.run prog (Noema.Config.start call)
    | throw "Noema did not return a scalar within the evaluation budget"
  let expected ← asExpr ty result
  unless Lean.Kernel.isDefEqGuarded env {} source expected do
    throw "Lean's kernel could not confirm the Noema result"
  return .obj [("args",.arr args),("result",Api.encLit result)]

def worker (path : System.FilePath) : IO UInt32 := do
  let p ← IO.ofExcept (Noema.Json.parse (← IO.FS.readFile path))
  let some (.str mod) := p.get? "module" | throw (IO.userError "module is required")
  let some (.str raw) := p.get? "name" | throw (IO.userError "name is required")
  let some (.arr cases) := p.get? "cases" | throw (IO.userError "cases are required")
  if cases.isEmpty then throw (IO.userError "at least one input case is required")
  let some m := Syntax.decodeNameLit ("`" ++ mod) | throw (IO.userError "invalid module")
  let some n := Syntax.decodeNameLit ("`" ++ raw) | throw (IO.userError "invalid name")
  initSearchPath (← findSysroot)
  let env ← importModules #[{module := m}] {}
  let some (.defnInfo d) := env.find? n | throw (IO.userError "expected a definition")
  unless env.getModuleIdxFor? n == env.getModuleIdx? m do throw (IO.userError "definition is from another module")
  unless d.safety == .safe && d.levelParams.isEmpty do throw (IO.userError "expected a safe monomorphic definition")
  let ctx : Lean.Core.Context := {fileName := mod,fileMap := FileMap.ofString ""}
  let (found,_) ← ((NoemaShell.Ingest.ingest [n]).run').toIO ctx {env}
  let tree := found.pruneTo [NoemaShell.Ingest.irName n]
  if let u :: _ := tree.unsupported then throw (IO.userError s!"{u.name}: {u.head}: {u.reason}")
  let objs ← IO.ofExcept ((Noema.Ingest.translate "lean" tree.decls).mapError fun ds =>
    String.intercalate ", " (ds.map fun err => err.decl ++ ": " ++ err.msg))
  let snap := Snapshot.ofList objs
  if let .error _ := Check.checkSnapshot snap then throw (IO.userError "invalid translated program")
  let id := "lean." ++ NoemaShell.Ingest.irName n
  let prog := snap.toProgram
  let checks ← cases.mapM fun c => do
    let .arr args := c | throw (IO.userError "each case must be a list of Noema literals")
    IO.ofExcept (compareCall env d prog id args)
  let objects := objs.map fun (key,obj) => J.arr [.str key,Api.encObject obj]
  IO.println (J.obj [("id",.str id),("checks",.arr checks),("objects",.arr objects)]).render
  return 0

end LeanElab.Definition
