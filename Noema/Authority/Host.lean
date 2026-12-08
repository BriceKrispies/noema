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
  | fileRead | fileWrite | fileMove | fileRemove | fileReadBegin | fileReadPoll | streamWrite
  | memRead | memBlock
  /-- WG-6519 (owner decision 2026-12-07): the metadata and the listing of a native path. -/
  | fileMeta | fileList
  | gpuOpen | gpuClose | gpuCreate | gpuDestroy | gpuWrite | gpuSubmit | gpuPresent | gpuRead
  deriving DecidableEq, Repr

def Kind.all : List Kind :=
  [.consoleWrite, .consoleRead, .clock, .random,
   .fsRead, .fsWrite, .fsCreate, .fsDelete, .fsList, .fsMeta,
   .netConnect, .netListen, .netResolve, .toolRun,
   .windowOpen, .windowClose, .windowTitle, .windowPlace, .windowInfo,
   .inputCapture, .inputShow, .inputPoll,
   .windowRestore, .windowPresent,
   .fileRead, .fileWrite, .fileMove, .fileRemove, .fileReadBegin, .fileReadPoll, .streamWrite,
   .memRead, .memBlock, .fileMeta, .fileList,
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
  | .fileRead => "host.file.read"
  | .fileWrite => "host.file.write"
  | .fileMove => "host.file.move"
  | .fileRemove => "host.file.remove"
  | .fileReadBegin => "host.file.readbegin"
  | .fileReadPoll => "host.file.readpoll"
  | .streamWrite => "host.stream.write"
  | .memRead => "host.mem.read"
  | .memBlock => "host.mem.block"
  | .fileMeta => "host.file.meta"
  | .fileList => "host.file.list"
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

/-- `host.FileRead(path, ranged, offset, length, limit)` (WG-6308): read a file named by a native path
(absolute or relative to the process's working directory, never normalised by the host).  `ranged` 0
reads the whole file; `ranged` 1 reads exactly `length` bytes at `offset` (u64 each).  `ranged` 3 is `ranged` 1 read
into a new native block, answered as the block's address (8 little-endian bytes).  A read of more
than `limit` bytes (a whole file longer than it, or a range longer than it) is not performed. -/
def FileReadTy : TypeId := "host.FileRead"
/-- `host.FileWrite(path, data, from, len, mode, offset, parents)`: write `data[from, from + len)`.
`mode` 0 creates or truncates the file, writes, flushes and commits it to the disk; 1 opens an existing
file for update and writes at `offset` (nothing is truncated); 2 creates or truncates a file opened for
update and writes at `offset`; 3 is 1, except that a file that does not exist is created empty (under
its parents) and then written.  `parents` 1 first creates every missing directory above the path
(a prefix the system refuses is left alone: the open that follows reports the real failure). -/
def FileWriteTy : TypeId := "host.FileWrite"
/-- `host.FileMove(from, to)`: move a file over another, replacing it, written through to the disk. -/
def FileMoveTy : TypeId := "host.FileMove"
/-- `host.FileAsync(id, path, offset, length, limit)`: a ranged read (as `FileRead` with `ranged` 1)
performed on a reader thread; the answer is collected with `host.file.readpoll`. -/
def FileAsyncTy : TypeId := "host.FileAsync"
/-- `host.FileOut(status, os, data)`: the outcome of a file operation as a value, not a run-ending
host error.  `status` is 0 done; 1 failed in the C library (`os` is `errno`); 2 failed in the system
(`os` is the system's last-error code); 6 more than the limit; 7 the range ends past the file's last
byte.  `data` holds the bytes of a successful read, otherwise it is empty. -/
def FileOutTy : TypeId := "host.FileOut"
/-- `host.FileDone(id, status, os, data)`: one finished asynchronous read, as `FileOut` with the
`id` it was begun with; `status` -1 (and `id` 0) when none has finished. -/
def FileDoneTy : TypeId := "host.FileDone"
/-- `host.FileMeta(path, follow)` (WG-6519): the metadata of the object a native path names; `follow` 1 follows a
link at the end of the path (Rust's `metadata`), 0 describes the link itself (`symlink_metadata`).  The answer is a
`FileOut` whose `data`, on success, is 9 bytes: the kind (0 file, 1 directory, 2 link: a reparse point whose tag is a
name surrogate, as a symbolic link or a junction), then the length as a little-endian `u64` (the file's size; what the
system reports for the others).  `host.file.list(path)` answers a `FileOut` whose `data` is the names of the
directory's entries (without `.` and `..`), as UTF-8, sorted bytewise, each followed by LF. -/
def FileMetaTy : TypeId := "host.FileMeta"
/-- `host.StreamWrite(stream, data, from, len)`: write `data[from, from + len)` as bytes (no line-end
translation) to the process's standard output (`stream` 1) or standard error (2), flushed; the
answer is whether the whole range was written. -/
def StreamWriteTy : TypeId := "host.StreamWrite"
/-- `host.MemRead(address, length)`: copy `length` bytes of the process's memory at `address` (a
descriptor a program holds, such as the 16-byte (address, length) record of nyn's by-reference
requests) into a byte buffer; address 0 with length 0 is the empty buffer. -/
def MemReadTy : TypeId := "host.MemRead"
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
  | .fileRead => ⟨.adt FileReadTy [], .adt FileOutTy []⟩
  | .fileWrite => ⟨.adt FileWriteTy [], .adt FileOutTy []⟩
  | .fileMove => ⟨.adt FileMoveTy [], .adt FileOutTy []⟩
  | .fileRemove => ⟨.str, .adt FileOutTy []⟩
  | .fileReadBegin => ⟨.adt FileAsyncTy [], .int⟩
  | .fileReadPoll => ⟨.unit, .adt FileDoneTy []⟩
  | .streamWrite => ⟨.adt StreamWriteTy [], .bool⟩
  | .memRead => ⟨.adt MemReadTy [], .bytes⟩
  | .memBlock => ⟨.bytes, .u64⟩
  | .fileMeta => ⟨.adt FileMetaTy [], .adt FileOutTy []⟩
  | .fileList => ⟨.str, .adt FileOutTy []⟩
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
   (FileReadTy, ⟨0, [⟨"mk", [.str, .int, .u64, .u64, .u64]⟩]⟩),
   (FileWriteTy, ⟨0, [⟨"mk", [.str, .bytes, .int, .int, .int, .u64, .int]⟩]⟩),
   (FileMoveTy, ⟨0, [⟨"mk", [.str, .str]⟩]⟩),
   (FileAsyncTy, ⟨0, [⟨"mk", [.u64, .str, .u64, .u64, .u64]⟩]⟩),
   (FileOutTy, ⟨0, [⟨"mk", [.int, .int, .bytes]⟩]⟩),
   (FileDoneTy, ⟨0, [⟨"mk", [.u64, .int, .int, .bytes]⟩]⟩),
   (FileMetaTy, ⟨0, [⟨"mk", [.str, .int]⟩]⟩),
   (StreamWriteTy, ⟨0, [⟨"mk", [.int, .bytes, .int, .int]⟩]⟩),
   (MemReadTy, ⟨0, [⟨"mk", [.u64, .u64]⟩]⟩),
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
  /-- a native absolute path (WG-6426), parsed by `parseNative` -/
  | native (p : String)
  /-- two native paths, both of which must be in scope (a move) -/
  | nativePair (a b : String)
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
  -- File requests name native absolute paths (WG-6426): their subject is the parsed path (or, for a
  -- move, both parsed paths), checked against the granted roots.  The stream and poll requests name
  -- no path: their subject is the unit.
  | .fileRead, .con t 0 [.lit (.str p), .lit (.int _), .lit (.u64 _), .lit (.u64 _), .lit (.u64 _)] =>
      if t == FileReadTy then some (.native p) else none
  | .fileWrite, .con t 0 [.lit (.str p), .lit (.bytes _), .lit (.int _), .lit (.int _), .lit (.int _),
      .lit (.u64 _), .lit (.int _)] =>
      if t == FileWriteTy then some (.native p) else none
  | .fileMove, .con t 0 [.lit (.str a), .lit (.str b)] =>
      if t == FileMoveTy then some (.nativePair a b) else none
  | .fileRemove, .lit (.str p) => some (.native p)
  | .fileReadBegin, .con t 0 [.lit (.u64 _), .lit (.str p), .lit (.u64 _), .lit (.u64 _), .lit (.u64 _)] =>
      if t == FileAsyncTy then some (.native p) else none
  | .fileReadPoll, .lit .unit => some .unit
  | .streamWrite, .con t 0 [.lit (.int _), .lit (.bytes _), .lit (.int _), .lit (.int _)] =>
      if t == StreamWriteTy then some .unit else none
  | .memRead, .con t 0 [.lit (.u64 _), .lit (.u64 _)] =>
      if t == MemReadTy then some .unit else none
  | .memBlock, .lit (.bytes _) => some .unit
  | .fileMeta, .con t 0 [.lit (.str p), .lit (.int _)] => if t == FileMetaTy then some (.native p) else none
  | .fileList, .lit (.str p) => some (.native p)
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
