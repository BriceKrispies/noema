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
  | windowOpen | windowClose | windowTitle | windowPlace | windowInfo
  | inputCapture | inputShow | inputPoll
  | windowRestore | windowPresent
  | gpuOpen | gpuClose | gpuCreate | gpuDestroy | gpuWrite | gpuSubmit | gpuPresent | gpuRead
  deriving DecidableEq, Repr

def Kind.all : List Kind :=
  [.consoleWrite, .consoleRead, .clock, .random,
   .fsRead, .fsWrite, .fsCreate, .fsDelete, .fsList, .fsMeta,
   .netConnect, .netListen, .netResolve, .toolRun,
   .windowOpen, .windowClose, .windowTitle, .windowPlace, .windowInfo,
   .inputCapture, .inputShow, .inputPoll,
   .windowRestore, .windowPresent,
   .gpuOpen, .gpuClose, .gpuCreate, .gpuDestroy, .gpuWrite, .gpuSubmit, .gpuPresent, .gpuRead]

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
  | .windowOpen => "host.window.open"
  | .windowClose => "host.window.close"
  | .windowTitle => "host.window.title"
  | .windowPlace => "host.window.place"
  | .windowInfo => "host.window.info"
  | .inputCapture => "host.input.capture"
  | .inputShow => "host.input.show"
  | .inputPoll => "host.input.poll"
  | .windowRestore => "host.window.restore"
  | .windowPresent => "host.window.present"
  | .gpuOpen => "host.gpu.open"
  | .gpuClose => "host.gpu.close"
  | .gpuCreate => "host.gpu.create"
  | .gpuDestroy => "host.gpu.destroy"
  | .gpuWrite => "host.gpu.write"
  | .gpuSubmit => "host.gpu.submit"
  | .gpuPresent => "host.gpu.present"
  | .gpuRead => "host.gpu.read"

def FsWriteTy : TypeId := "host.FsWrite"
def NetReqTy : TypeId := "host.NetReq"
/-- `host.ToolReq(tool, values, inputs)`: the identity of a `tool` object, the
JSON array of argument-hole values, and the JSON object of input blobs. -/
def ToolReqTy : TypeId := "host.ToolReq"
/-- `host.WindowOpen(title, width, height)`: a window of the given client size, placed by policy. -/
def WindowOpenTy : TypeId := "host.WindowOpen"
/-- `host.WindowTitle(handle, title)`. -/
def WindowTitleTy : TypeId := "host.WindowTitle"
/-- `host.WindowPlace(handle, x, y, width, height, style)`: an outer rectangle the placement policy
computed, and the style (0 overlapped frame, 1 borderless). -/
def WindowPlaceTy : TypeId := "host.WindowPlace"
/-- `host.WindowInfo`: the facts placement reads, all integers: the monitor work area (left, top,
right, bottom), the monitor rectangle (the same four), the DPI, the frame width and height (outer
minus client, at that DPI), the restored windowed rectangle (left, top, right, bottom) and 1 when it
exists (0 when it does not). -/
def WindowInfoTy : TypeId := "host.WindowInfo"
/-- `host.WindowRestore(handle, left, top, right, bottom)`: seeds the restored windowed rectangle
(the policy's input for a later placement; the caller persists it, e.g. with the filesystem). -/
def WindowRestoreTy : TypeId := "host.WindowRestore"
/-- `host.WindowPresent(handle, width, height, pixels)`: a BGRA frame (32 bits a pixel, top row first)
stretched to the client area. -/
def WindowPresentTy : TypeId := "host.WindowPresent"
/-- `host.InputCapture(handle, mode)`: a pointer capture state (0 free, 1 confined, 2 held). -/
def InputCaptureTy : TypeId := "host.InputCapture"

/-- `host.GpuCreate(device, what, spec)`: a resource of the kind `what` (the executor's table: buffer,
image, shader module, pipeline, and so on), described by the bytes `spec`. -/
def GpuCreateTy : TypeId := "host.GpuCreate"
/-- `host.GpuDestroy(device, resource)`. -/
def GpuDestroyTy : TypeId := "host.GpuDestroy"
/-- `host.GpuWrite(device, resource, offset, data)`: bytes into a resource. -/
def GpuWriteTy : TypeId := "host.GpuWrite"
/-- `host.GpuSubmit(device, commands)`: one batch of commands, in the executor's command encoding. -/
def GpuSubmitTy : TypeId := "host.GpuSubmit"
/-- `host.GpuPresent(device, window, image)`: an image to a window's client area. -/
def GpuPresentTy : TypeId := "host.GpuPresent"
/-- `host.GpuRead(device, resource, offset, length)`: bytes out of a resource. -/
def GpuReadTy : TypeId := "host.GpuRead"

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
  | .windowOpen => ⟨.adt WindowOpenTy [], .int⟩
  | .windowClose => ⟨.int, .unit⟩
  | .windowTitle => ⟨.adt WindowTitleTy [], .unit⟩
  | .windowPlace => ⟨.adt WindowPlaceTy [], .unit⟩
  | .windowInfo => ⟨.int, .adt WindowInfoTy []⟩
  | .inputCapture => ⟨.adt InputCaptureTy [], .unit⟩
  | .inputShow => ⟨.bool, .unit⟩
  | .inputPoll => ⟨.unit, .str⟩
  | .windowRestore => ⟨.adt WindowRestoreTy [], .unit⟩
  | .windowPresent => ⟨.adt WindowPresentTy [], .unit⟩
  | .gpuOpen => ⟨.int, .int⟩
  | .gpuClose => ⟨.int, .unit⟩
  | .gpuCreate => ⟨.adt GpuCreateTy [], .int⟩
  | .gpuDestroy => ⟨.adt GpuDestroyTy [], .unit⟩
  | .gpuWrite => ⟨.adt GpuWriteTy [], .unit⟩
  | .gpuSubmit => ⟨.adt GpuSubmitTy [], .int⟩
  | .gpuPresent => ⟨.adt GpuPresentTy [], .unit⟩
  | .gpuRead => ⟨.adt GpuReadTy [], .bytes⟩

/-- Host algebraic types: `FsWrite(path, data)` and `NetReq(host, port, payload)`, and the
window and input requests. -/
def hostTypes : List (TypeId × TypeDecl) :=
  [(FsWriteTy, ⟨0, [⟨"mk", [.str, .str]⟩]⟩),
   (NetReqTy, ⟨0, [⟨"mk", [.str, .int, .str]⟩]⟩),
   (ToolReqTy, ⟨0, [⟨"mk", [.str, .str, .str]⟩]⟩),
   (WindowOpenTy, ⟨0, [⟨"mk", [.str, .int, .int]⟩]⟩),
   (WindowTitleTy, ⟨0, [⟨"mk", [.int, .str]⟩]⟩),
   (WindowPlaceTy, ⟨0, [⟨"mk", [.int, .int, .int, .int, .int, .int]⟩]⟩),
   (WindowInfoTy, ⟨0, [⟨"mk", List.replicate 16 .int⟩]⟩),
   (WindowRestoreTy, ⟨0, [⟨"mk", List.replicate 5 .int⟩]⟩),
   (WindowPresentTy, ⟨0, [⟨"mk", [.int, .int, .int, .bytes]⟩]⟩),
   (InputCaptureTy, ⟨0, [⟨"mk", [.int, .int]⟩]⟩),
   (GpuCreateTy, ⟨0, [⟨"mk", [.int, .int, .bytes]⟩]⟩),
   (GpuDestroyTy, ⟨0, [⟨"mk", [.int, .int]⟩]⟩),
   (GpuWriteTy, ⟨0, [⟨"mk", [.int, .int, .int, .bytes]⟩]⟩),
   (GpuSubmitTy, ⟨0, [⟨"mk", [.int, .bytes]⟩]⟩),
   (GpuPresentTy, ⟨0, [⟨"mk", [.int, .int, .int]⟩]⟩),
   (GpuReadTy, ⟨0, [⟨"mk", [.int, .int, .int, .int]⟩]⟩)]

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
  -- Window and input requests carry no path or destination: their subject is the unit.  The
  -- window handle is checked by the executor (a stale handle is a failed answer, not a refusal).
  | .windowOpen, .con t 0 [.lit (.str _), .lit (.int _), .lit (.int _)] =>
      if t == WindowOpenTy then some .unit else none
  | .windowClose, .lit (.int _) => some .unit
  | .windowTitle, .con t 0 [.lit (.int _), .lit (.str _)] =>
      if t == WindowTitleTy then some .unit else none
  | .windowPlace, .con t 0 [.lit (.int _), .lit (.int _), .lit (.int _), .lit (.int _), .lit (.int _), .lit (.int _)] =>
      if t == WindowPlaceTy then some .unit else none
  | .windowInfo, .lit (.int _) => some .unit
  | .inputCapture, .con t 0 [.lit (.int _), .lit (.int _)] =>
      if t == InputCaptureTy then some .unit else none
  | .inputShow, .lit (.bool _) => some .unit
  | .inputPoll, .lit .unit => some .unit
  | .windowRestore, .con t 0 [.lit (.int _), .lit (.int _), .lit (.int _), .lit (.int _), .lit (.int _)] =>
      if t == WindowRestoreTy then some .unit else none
  | .windowPresent, .con t 0 [.lit (.int _), .lit (.int _), .lit (.int _), .lit (.bytes _)] =>
      if t == WindowPresentTy then some .unit else none
  -- GPU requests (WG-6309) carry no path or destination either: their subject is the unit.  The
  -- device and resource handles are checked by the executor.
  | .gpuOpen, .lit (.int _) => some .unit
  | .gpuClose, .lit (.int _) => some .unit
  | .gpuCreate, .con t 0 [.lit (.int _), .lit (.int _), .lit (.bytes _)] =>
      if t == GpuCreateTy then some .unit else none
  | .gpuDestroy, .con t 0 [.lit (.int _), .lit (.int _)] =>
      if t == GpuDestroyTy then some .unit else none
  | .gpuWrite, .con t 0 [.lit (.int _), .lit (.int _), .lit (.int _), .lit (.bytes _)] =>
      if t == GpuWriteTy then some .unit else none
  | .gpuSubmit, .con t 0 [.lit (.int _), .lit (.bytes _)] =>
      if t == GpuSubmitTy then some .unit else none
  | .gpuPresent, .con t 0 [.lit (.int _), .lit (.int _), .lit (.int _)] =>
      if t == GpuPresentTy then some .unit else none
  | .gpuRead, .con t 0 [.lit (.int _), .lit (.int _), .lit (.int _), .lit (.int _)] =>
      if t == GpuReadTy then some .unit else none
  | _, _ => none

end Noema.Authority
