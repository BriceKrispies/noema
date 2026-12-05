import Noema.Core.Machine
/-!
# Authority: the host effect vocabulary

Effect operations reserved under the `host.` prefix are the *only* way a
program can ask the outside world for anything.  Each has a closed kernel
signature (`EffDecl`) so that programs using them are type-checked like any
other effect.  Which of them a particular run may use is decided by
`Noema.Authority.authorize` (module `Noema.Authority.Policy`); this module only
fixes the vocabulary and says where each operation's *scope subject* (the path
or destination it acts on) sits in its argument.

Tuples do not exist in the kernel, so operations with several inputs take a
closed ADT declared here: `host.FsWrite` (path, data), `host.NetReq`
(host, port, payload) and `host.ToolReq` (tool id, argument values, input blobs).

`host.tool.run` runs an external tool declared by a `tool` semantic object.  Its
scope subject is the *tool id as a single path component*: a grant scoped
`.path [id]` admits exactly that tool, `.path []` and `.any` admit every tool.

**Console channels.**  `host.console.*` are the explicitly supplied stdin and
stdout channels.  They are *not* default-granted: they need a `consoleRead` /
`consoleWrite` grant like everything else.  The shell adds
`Policy.consoleChannels` to a run's execution policy only when its caller
explicitly supplied those channels.  Default policy: everything denied.
-/
namespace Noema.Authority

/-- Kinds of host authority; one per host effect operation. -/
inductive Kind where
  | consoleWrite | consoleRead | clock | random
  | fsRead | fsWrite | fsCreate | fsDelete | fsList | fsMeta
  | netConnect | netListen | netResolve
  | toolRun
  deriving DecidableEq, Repr

def Kind.all : List Kind :=
  [.consoleWrite, .consoleRead, .clock, .random,
   .fsRead, .fsWrite, .fsCreate, .fsDelete, .fsList, .fsMeta,
   .netConnect, .netListen, .netResolve, .toolRun]

/-- The effect operation id of each kind. -/
def Kind.op : Kind → EffId
  | .consoleWrite => "host.console.write"
  | .consoleRead => "host.console.read"
  | .clock => "host.clock.now"
  | .random => "host.random.u64"
  | .fsRead => "host.fs.read"
  | .fsWrite => "host.fs.write"
  | .fsCreate => "host.fs.create"
  | .fsDelete => "host.fs.delete"
  | .fsList => "host.fs.list"
  | .fsMeta => "host.fs.meta"
  | .netConnect => "host.net.connect"
  | .netListen => "host.net.listen"
  | .netResolve => "host.net.resolve"
  | .toolRun => "host.tool.run"

def FsWriteTy : TypeId := "host.FsWrite"
def NetReqTy : TypeId := "host.NetReq"
/-- `host.ToolReq(tool, values, inputs)`: the identity of a `tool` object, the
JSON array of argument-hole values, and the JSON object of input blobs. -/
def ToolReqTy : TypeId := "host.ToolReq"

/-- Closed signature of each host operation. -/
def Kind.decl : Kind → EffDecl
  | .consoleWrite => ⟨.str, .unit⟩
  | .consoleRead => ⟨.unit, .str⟩
  | .clock => ⟨.unit, .int⟩
  | .random => ⟨.unit, .u64⟩
  | .fsRead => ⟨.str, .str⟩
  | .fsWrite => ⟨.adt FsWriteTy [], .unit⟩
  | .fsCreate => ⟨.str, .unit⟩
  | .fsDelete => ⟨.str, .unit⟩
  | .fsList => ⟨.str, .str⟩
  | .fsMeta => ⟨.str, .int⟩
  | .netConnect => ⟨.adt NetReqTy [], .str⟩
  | .netListen => ⟨.adt NetReqTy [], .str⟩
  | .netResolve => ⟨.str, .str⟩
  | .toolRun => ⟨.adt ToolReqTy [], .str⟩

/-- Host algebraic types: `FsWrite(path, data)` and `NetReq(host, port, payload)`. -/
def hostTypes : List (TypeId × TypeDecl) :=
  [(FsWriteTy, ⟨0, [⟨"mk", [.str, .str]⟩]⟩),
   (NetReqTy, ⟨0, [⟨"mk", [.str, .int, .str]⟩]⟩),
   (ToolReqTy, ⟨0, [⟨"mk", [.str, .str, .str]⟩]⟩)]

/-- All host effect operations with their signatures. -/
def hostEffects : List (EffId × EffDecl) :=
  Kind.all.map fun k => (k.op, k.decl)

/-- An operation id is reserved for the host when it starts with `host.`. -/
def isHostOp (op : EffId) : Bool := op.startsWith "host."

/-- The kind of a *known* host operation. -/
def Kind.ofOp (op : EffId) : Option Kind := Kind.all.find? fun k => k.op == op

theorem Kind.ofOp_op (k : Kind) : Kind.ofOp k.op = some k := by
  cases k <;> decide +kernel

theorem Kind.ofOp_sound {op : EffId} {k : Kind} (h : Kind.ofOp op = some k) : k.op = op := by
  unfold Kind.ofOp at h
  have := List.find?_some h
  simpa using this

theorem Kind.op_isHost (k : Kind) : isHostOp k.op = true := by
  cases k <;> decide +kernel

/-- Every known host operation is in the reserved namespace. -/
theorem Kind.ofOp_isHost {op : EffId} {k : Kind} (h : Kind.ofOp op = some k) :
    isHostOp op = true := by
  rw [← Kind.ofOp_sound h]; exact Kind.op_isHost k

/-- The (unnormalised) scope subject carried in a request argument. -/
inductive RawSubject where
  | unit
  | path (p : String)
  | net (host : String) (port : Int)
  | name (host : String)
  deriving DecidableEq, Repr

/-- Extract the scope subject of a request.  `none` means the argument does not
have the shape the operation's signature requires. -/
def rawSubject (k : Kind) (arg : Value) : Option RawSubject :=
  match k, arg with
  | .consoleWrite, .lit (.str _) => some .unit
  | .consoleRead, .lit .unit => some .unit
  | .clock, .lit .unit => some .unit
  | .random, .lit .unit => some .unit
  | .fsRead, .lit (.str p) => some (.path p)
  | .fsCreate, .lit (.str p) => some (.path p)
  | .fsDelete, .lit (.str p) => some (.path p)
  | .fsList, .lit (.str p) => some (.path p)
  | .fsMeta, .lit (.str p) => some (.path p)
  | .fsWrite, .con t 0 [.lit (.str p), .lit (.str _)] =>
      if t == FsWriteTy then some (.path p) else none
  | .netConnect, .con t 0 [.lit (.str h), .lit (.int p), .lit (.str _)] =>
      if t == NetReqTy then some (.net h p) else none
  | .netListen, .con t 0 [.lit (.str h), .lit (.int p), .lit (.str _)] =>
      if t == NetReqTy then some (.net h p) else none
  | .netResolve, .lit (.str h) => some (.name h)
  | .toolRun, .con t 0 [.lit (.str id), .lit (.str _), .lit (.str _)] =>
      if t == ToolReqTy then some (.path id) else none
  | _, _ => none

end Noema.Authority
