import LeanElab.Index

namespace LeanElab.Definition
open Noema NoemaShell
open Noema.Json (J)

/-- Install the complete checked translation atomically. Rechecking an existing
definition is allowed, silently replacing another translation is not. -/
def plugin : Plugin where
  name := "lean-definition"
  methods := fun _ => [("lean.checkDefinition",
    "Lower a compiled definition, check its Noema program, compare scalar calls with Lean kernel equality and store it. Params: module, name, cases (nonempty array of arrays of Noema literals).",
    fun sv p => Repo.ioErr do
      IO.FS.withTempFile fun h path => do
        h.putStr p.render
        h.flush
        let out ← exporterOutput #["--check-definition",path.toString]
        unless out.exitCode == 0 do throw (IO.userError out.stderr)
        let reply ← IO.ofExcept (Noema.Json.parse out.stdout)
        let some (.str id) := reply.get? "id" | throw (IO.userError "missing translated id")
        let some (.arr checks) := reply.get? "checks" | throw (IO.userError "missing checks")
        let some (.arr objects) := reply.get? "objects" | throw (IO.userError "missing translation")
        let snap := (Repo.headSnapshot sv).getD Snapshot.empty
        let mut ops := #[]
        for pair in objects do
          let .arr [.str key,v] := pair | throw (IO.userError "invalid object pair")
          let obj ← IO.ofExcept (Api.decObject v)
          if let some prev := snap.get? key then
            unless prev == obj do throw (IO.userError s!"different object already stored at {key}")
          else ops := ops.push (J.obj [("put",pair)])
        let summary := [("id",J.str id),("checks",.arr checks),("objects",.num objects.length)]
        if ops.isEmpty then return .obj summary
        return .obj (("_commit",.obj [("ops",.arr ops.toList),
            ("message",.str ("Check compiled definition " ++ id))]) :: summary))]

end LeanElab.Definition
