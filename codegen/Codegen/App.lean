import Codegen.Runtime
import Noema.Core.Syntax
/-!
# An application as exports of a store: the host-operation check (WG-6703)

An application emitted by the Rust target is `init`, `step` and `view` (definitions of a store, exported by
`Codegen.Kernel.buildExports`) and a trusted runtime (`Codegen.TrustedRuntime`) that executes the commands `step`
returns.  Pure code cannot call the runtime; the only link is a closed sum type of commands, declared in the
store, that must be the runtime's declared operations: one constructor per operation in declaration order, named
as `TrustedRuntime.ctorName` names it, with the operation's parameter types.  `commandProblems` names every
difference, so a command with no declared operation (and so no authority to check) cannot be emitted.
-/
namespace Codegen.App

open Codegen

/-- The kernel type a host operation's parameter type stands for: text is a `str`, a fixed width is itself. -/
def kernelTy : Codegen.Ty → Option Noema.Ty
  | .uint 8 => some .u8
  | .uint 16 => some .u16
  | .uint 32 => some .u32
  | .uint 64 => some .u64
  | .sint 8 => some .i8
  | .sint 16 => some .i16
  | .sint 32 => some .i32
  | .sint 64 => some .i64
  | .array (.uint 8) => some .str
  | .array (.uint 32) => some (.array .u32)
  | _ => none

def opProblems (o : HostOp) (c : Noema.CtorDecl) : List String :=
  (if c.name != TrustedRuntime.ctorName o.name then
     [String.join ["host.op.name:", o.name, " is the constructor ", c.name, ", expected ", TrustedRuntime.ctorName o.name]]
   else []) ++
  (if c.fields.length != o.params.length then
     [String.join ["host.op.arity:", o.name, " has ", toString c.fields.length, " fields, the operation ", toString o.params.length]]
   else
     (c.fields.zip o.params).filterMap fun (ft, (pn, pt)) =>
       match kernelTy pt with
       | some k => if k.fmt == ft.fmt then none else some (String.join ["host.op.type:", o.name, ".", pn, " is ", ft.fmt, ", expected ", k.fmt])
       | none => some (String.join ["host.op.type:", o.name, ".", pn, " has no kernel type"]))

/-- Every difference between the store's command type and the runtime's declared operations. -/
def commandProblems (P : Noema.Program) (rt : TrustedRuntime) (ty : String) : List String :=
  match P.type? ty with
  | none => [String.append "host.command.type-missing:" ty]
  | some td =>
    (if td.ctors.length != rt.ops.length then
       [String.join ["host.command.arity:", ty, " has ", toString td.ctors.length, " constructors, the runtime declares ",
         toString rt.ops.length, " operations"]]
     else []) ++
    ((rt.ops.zip (List.range rt.ops.length)).flatMap fun (o, i) =>
      match td.ctors[i]? with
      | none => [String.append "host.op.unmapped:" o.name]
      | some c => opProblems o c)

/-- One line per operation: the constructor of the emitted sum, its position, its fields and the authority that
must be granted. -/
def interface (rt : TrustedRuntime) : List String :=
  (rt.ops.zip (List.range rt.ops.length)).map fun (o, i) =>
    String.join ["C", toString i, " ", TrustedRuntime.ctorName o.name, " = op ", o.name, "(",
      TrustedRuntime.joinWith "," (o.params.map fun p => String.join [p.1, ":", TrustedRuntime.tyText p.2]),
      ") authority ", o.authority]

end Codegen.App
