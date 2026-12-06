import Codegen.Code
/-!
# `Codegen.Backend.Ir`: the Noema IR as the C backend receives it (WG-6274)

A mirror of `Noema.Compile.IRProgram` in the ingestible subset, so that the backend
(`Codegen.Backend.Lower`) is an ordinary Noema definition: it is committed to the store as
kernel objects and run on the reference machine, and its own IR can be fed back to it (the
bootstrap fixpoint).  The adapter from `Noema.Compile.IRProgram` to this mirror is ordinary Lean
in the shell (`NoemaShell.CBackend`); it does the only conversions a Noema program cannot do
(`Lit` payloads, `Prim` names, the UTF-8 bytes of every string).

Correspondence with `Noema.Compile.IRExpr`:

* `vr i`, `lt l`, `clo f`, `app f a`, `letb v b`, `glob g`, `con t k args`, `cas s alts`,
  `ifx c t e`, `fl msg` are the constructors of `IRExpr` (`var`, `lit`, `mkClo`, `app`, `letE`,
  `global`, `con`, `case`, `ite`, `fail`); `prm name ns args` is `prim p args` where `name` is
  the constructor of `Noema.Prim` and `ns` its numeric parameters (operator and width codes, see
  the runtime); `perf op a` is `perform op a`.
* Strings are lists of UTF-8 bytes (`List Nat`), so the runtime never handles Lean strings.
* Integers are `Int` in the mirror as in the IR; the adapter refuses literals outside 64 bits.
-/
namespace Codegen.Backend

/-- Literal payloads.  `bits k v`: a fixed-width or float value; `k` is the kind code of the
runtime (4 u8, 5 u16, 6 u32, 7 u64, 8 i32, 9 i64, 10 f32, 11 f64, and from WG-6416 13 i8, 14 i16,
17 char with its code point) and `v` its bit pattern.  `wide k lo hi` is a 128-bit integer (kind 15
u128, 16 i128) as its low and high 64-bit words. -/
inductive XLit where
  | int : Int → XLit
  | bool : Bool → XLit
  | unit : XLit
  | str : List Nat → XLit
  | bits : Nat → Nat → XLit
  | bytes : List Nat → XLit
  | wide : Nat → Nat → Nat → XLit

/-- IR expressions (de Bruijn variables into the runtime environment, as in the IR). -/
inductive XExpr where
  | vr : Nat → XExpr
  | lt : XLit → XExpr
  | clo : Nat → XExpr
  | app : XExpr → XExpr → XExpr
  | letb : XExpr → XExpr → XExpr
  | glob : Nat → XExpr
  /-- constructor: type name (bytes), tag, arguments -/
  | con : List Nat → Nat → List XExpr → XExpr
  | cas : XExpr → List XExpr → XExpr
  /-- primitive: its name (a C identifier suffix), numeric parameters, arguments -/
  | prm : String → List Nat → List XExpr → XExpr
  | ifx : XExpr → XExpr → XExpr → XExpr
  /-- effect request: operation (bytes) and argument -/
  | perf : List Nat → XExpr → XExpr
  /-- structured failure with its message (bytes) -/
  | fl : List Nat → XExpr
  /-- the run-time input: the compact encoding of a data value, read from standard input once
  (`nrt_input`); the entry of a program that takes an argument applies its function to it -/
  | inp : XExpr

/-- Scope of a grant: every subject (`any`), the unit subject (`unscoped`), or paths below a root
(its components, as UTF-8 bytes; `path`).  The kernel's `Noema.Authority.Scope` without the
network scopes, which the C backend does not decide. -/
inductive XScope where
  | any : XScope
  | unscoped : XScope
  | path : List (List Nat) → XScope

/-- One capability of the run's effective authority: the kind code (the index of the kind in
`Noema.Authority.Kind.all`, which is also the order of the runtime's operation table) and its
scope.  Only the kinds the C runtime decides are present (`Noema.Backend.Host` network and tool
kinds are refused by the lowering). -/
inductive XCap where
  | mk : Nat → XScope → XCap

/-- A whole program: its lifted functions, its globals, its entry expression, and the capabilities
of its effective authority (the runtime's authority plan, decided by `nrt_perform`), and the field
counts of the constructors of every type the program may match on (`Noema.Compile.typeTable`):
they bound the arities a `case` alternative is entered with, which decide the environment slots a
closure may leave out (`Codegen.Backend.needE`).  A closure may only refer to functions before it,
as `Noema.Compile.lower` builds the table. -/
inductive XProgram where
  | mk : List XExpr → List XExpr → XExpr → List XCap → List (List Nat) → XProgram

end Codegen.Backend
