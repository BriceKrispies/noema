/-!
# `NynPlugin.Mir`: nyn's MIR as Noema data (plugin, source side)

The types a Noema program receives a nyn function in.  They are nyn-specific and belong to the
nyn plugin, not to Noema's core or to the target-neutral `Codegen` layer
(`docs/design/c-emitter.md` §2).  Authoring source in the ingestible Lean subset: committed to
the store as kernel types `lean.NynPlugin.*`.

They are the NMIR v1 function (`Noema.Nyn.NMIR.Function`) with three changes made by the
adapter (`CEmitProbe.toMir`), all of them re-arrangements of data the file holds:

* each block owns the instructions it emits (its run up to the terminator's `position`) instead
  of indexing the function's arena;
* descriptor *forms* (Rust `Debug` text in NMIR v1) are parsed into `Rep`, `Ret` and `Sig`;
* the `i128` immediate is a signed `Int`.

Codes keep NMIR v1's numbering (`opcode`, `terminator` vocabularies); the meanings of `aux`
codes and operand slots are nyn's (`crates/nyn-mir/src/{opcodes,operators}.rs`, NMIR v1 pin:
the `wg-6233` worktree), see `NynPlugin.Lower`.
-/
namespace NynPlugin

/-- A register's value class (NMIR `value_class`; aggregates and vectors never reach a register
in the valley, and the adapter refuses them). -/
inductive Cls where
  | int | float | ptr

inductive Rep where
  | mk : Cls → Nat → Rep

/-- How a function or call returns: nothing, a scalar, or the caller storage's address. -/
inductive Ret where
  | none : Ret
  | direct : Rep → Ret
  | indirect : Ret

inductive Sig where
  | mk : List Rep → Ret → Sig

/-- A symbol slot: its linker name, whether it is a function, and the static defining it here. -/
inductive Sym where
  | mk : String → Bool → Option Nat → Sym

inductive Static where
  /-- bytes, alignment, mutable. -/
  | mk : List Nat → Nat → Bool → Static

inductive StackObj where
  | mk : Nat → Nat → StackObj

inductive Inst where
  /-- op, dest, operands 0..2, immediate, symbol, stack object, signature, arguments, aux. -/
  | mk : Nat → Option Nat → Option Nat → Option Nat → Option Nat → Int → Option Nat → Option Nat →
      Option Nat → List Nat → Nat → Inst

inductive Case where
  | mk : Int → Nat → List Nat → Case

inductive Term where
  /-- kind, condition, value, target 0, target 1, their arguments, default, its arguments,
  cases, aux. -/
  | mk : Nat → Option Nat → Option Nat → Option Nat → Option Nat → List Nat → List Nat →
      Option Nat → List Nat → List Case → Nat → Term

inductive Block where
  | mk : List Nat → List Inst → Option Term → Block

inductive Param where
  | mk : Nat → Rep → Param

inductive Fn where
  /-- index in the module, linker symbol, parameters, result, register reprs, stack objects,
  symbols, statics, signatures, entry block, blocks, aggregate bytes of the tail reserve (the
  incoming-argument area a tail-call cycle shares, see `NynPlugin.Lower`). -/
  | mk : Nat → String → List Param → Ret → List Rep → List StackObj → List Sym → List Static →
      List Sig → Nat → List Block → Nat → Fn

end NynPlugin
