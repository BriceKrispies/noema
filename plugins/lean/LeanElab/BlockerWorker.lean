import LeanElab.DataReflection

/-! Diagnostics belong to a failed verification attempt. They never
supply a program, a candidate term or a successful verification result. -/
namespace LeanElab
open Lean Noema Noema.Layer1

structure Blocker where
  stage : String
  code : String
  detail : String
  dependency : String := ""

namespace Blocker

def record (n : Name) (b : Blocker) : DataVal :=
  let dep := if b.dependency == n.toString then "" else b.dependency
  .con "Blocker" 0 [strD n.toString,strD b.stage,strD b.code,strD b.detail,strD dep]

def stop [MonadExceptOf Blocker m] (stage code detail : String) (dependency := "") : m α :=
  throwThe Blocker ⟨stage,code,detail,dependency⟩

/-- A head such as 'fvar' or 'callback' describes the operation, not
a Lean declaration. Only report a dependency that the environment owns. -/
private def frontend (env : Environment) (n : Name) (head reason : String) : Blocker :=
  let dep := if (env.find? head.toName).isSome then head else n.toString
  let code := match head with
    | "dite" => "dependent-conditional"
    | "Decidable" => "decision-instance"
    | _ =>
      if reason.startsWith "recursor" then "recursor"
      else if reason.startsWith "opaque constant" then "opaque-dependency"
      else if reason.startsWith "typeclass" then "typeclass"
      else if reason.startsWith "proof" then "proof-dependent"
      else if reason.startsWith "indexed" then "indexed-type"
      else "unsupported-construct"
  ⟨"translation",code,s!"{n} uses {head} ({reason})",dep⟩

def ingest (n : Name) (state : NoemaShell.Ingest.St) :
    ExceptT Blocker MetaM NoemaShell.Ingest.St := do
  let (result,next) ← (NoemaShell.Ingest.ingestOne n).run.run state
  if let .error e := result then throwThe Blocker (frontend (← getEnv) n e.head e.reason)
  if let some e := next.unsupported[0]? then throwThe Blocker (frontend (← getEnv) n e.head e.reason)
  return next

def translate (pre : String) (decls : List Noema.Ingest.IngestDecl) :
    ExceptT Blocker IO (List (ObjId × SemObject)) := do
  match Noema.Ingest.translate pre decls with
  | .ok objects => return objects
  | .error (err :: _) => stop "translation" "noema-ir" (err.msg.take 512).toString err.decl
  | .error [] => stop "translation" "noema-ir" "Noema IR translation returned no program"

end Blocker
end LeanElab
